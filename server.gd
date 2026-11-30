extends Node
## Shadow Heist dedicated-server foundation.
## This implements WebSocket transport + room/lobby lifecycle only.
## Gameplay RPC replication still needs to be ported from the current main.gd.

const DEFAULT_PORT := 9080
const MAX_CONNECTIONS := 64
const MAX_PLAYERS_PER_ROOM := 4

var ws_peer: WebSocketMultiplayerPeer
var rooms: Dictionary = {} # room_code -> { "owner": peer_id, "members": Array[int], "state": String }
var peer_room: Dictionary = {} # peer_id -> room_code


func _ready() -> void:
	var port := DEFAULT_PORT
	var render_port := OS.get_environment("PORT")

	if not render_port.is_empty():
		port = int(render_port)

	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--port="):
			port = int(arg.trim_prefix("--port="))

	ws_peer = WebSocketMultiplayerPeer.new()

	var err := ws_peer.create_server(port, "0.0.0.0")

	if err != OK:
		push_error("Could not start WebSocket server on port %d (error %d)" % [port, err])
		get_tree().quit(1)
		return

	multiplayer.multiplayer_peer = ws_peer
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)

	print("Shadow Heist WebSocket lobby server listening on port %d" % port)
	print("Transport ready. Gameplay replication is not yet connected to this server.")


func _on_peer_connected(peer_id: int) -> void:
    print("WebSocket peer connected: ", peer_id)
    client_status.rpc_id(peer_id, "connected", "Connected to Shadow Heist server. Create or join a room.")

func _on_peer_disconnected(peer_id: int) -> void:
    print("WebSocket peer disconnected: ", peer_id)
    _remove_from_room(peer_id)

@rpc("any_peer", "call_remote", "reliable")
func request_create_room() -> void:
    var peer_id := multiplayer.get_remote_sender_id()
    _remove_from_room(peer_id)
    var code := _new_room_code()
    rooms[code] = {"owner": peer_id, "members": [peer_id], "state": "lobby"}
    peer_room[peer_id] = code
    room_created.rpc_id(peer_id, code, _room_members(code))

@rpc("any_peer", "call_remote", "reliable")
func request_join_room(code: String) -> void:
    var peer_id := multiplayer.get_remote_sender_id()
    code = code.strip_edges().to_upper()
    if not rooms.has(code):
        client_status.rpc_id(peer_id, "error", "Room not found.")
        return
    var room: Dictionary = rooms[code]
    if room.state != "lobby":
        client_status.rpc_id(peer_id, "error", "That match has already started.")
        return
    if room.members.size() >= MAX_PLAYERS_PER_ROOM:
        client_status.rpc_id(peer_id, "error", "Room is full (maximum 4 players).")
        return
    _remove_from_room(peer_id)
    room.members.append(peer_id)
    peer_room[peer_id] = code
    rooms[code] = room
    _broadcast_room(code)

@rpc("any_peer", "call_remote", "reliable")
func request_leave_room() -> void:
    _remove_from_room(multiplayer.get_remote_sender_id())

@rpc("any_peer", "call_remote", "reliable")
func request_start_match() -> void:
    var peer_id := multiplayer.get_remote_sender_id()
    if not peer_room.has(peer_id):
        return
    var code: String = peer_room[peer_id]
    var room: Dictionary = rooms[code]
    if room.owner != peer_id:
        client_status.rpc_id(peer_id, "error", "Only the room owner can start the match.")
        return
    room.state = "starting"
    rooms[code] = room
    _broadcast_room(code)

@rpc("authority", "call_remote", "reliable")
func room_created(code: String, members: Array) -> void:
    pass

@rpc("authority", "call_remote", "reliable")
func room_updated(code: String, owner_id: int, members: Array, state: String) -> void:
    pass

@rpc("authority", "call_remote", "reliable")
func client_status(kind: String, message: String) -> void:
    pass

func _broadcast_room(code: String) -> void:
    if not rooms.has(code):
        return
    var room: Dictionary = rooms[code]
    var snapshot := _room_members(code)
    for id in room.members:
        room_updated.rpc_id(id, code, room.owner, snapshot, room.state)

func _room_members(code: String) -> Array:
    var result: Array = []
    if not rooms.has(code):
        return result
    for id in rooms[code].members:
        result.append({"peer_id": id, "is_owner": id == rooms[code].owner})
    return result

func _remove_from_room(peer_id: int) -> void:
    if not peer_room.has(peer_id):
        return
    var code: String = peer_room[peer_id]
    peer_room.erase(peer_id)
    if not rooms.has(code):
        return
    var room: Dictionary = rooms[code]
    room.members.erase(peer_id)
    if room.members.is_empty():
        rooms.erase(code)
        return
    if room.owner == peer_id:
        room.owner = room.members[0]
    rooms[code] = room
    _broadcast_room(code)

func _new_room_code() -> String:
    const ALPHABET := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
    var rng := RandomNumberGenerator.new()
    rng.randomize()
    var code := ""
    for i in range(6):
        code += ALPHABET[rng.randi_range(0, ALPHABET.length() - 1)]
    while rooms.has(code):
        code = _new_room_code()
    return code
