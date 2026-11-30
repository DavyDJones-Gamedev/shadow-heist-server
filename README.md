# Shadow Heist HTTP + WebSocket lobby foundation

- HTTP health endpoint: GET /health
- WebSocket endpoint: /
- JSON messages: set_name, create_room, join_room, leave_room, start_match, ping

## Render
Runtime: Docker; Dockerfile: ./Dockerfile; health check path: /health.
Remove any manually configured PORT variable so Render can supply its assigned port.

## Compatibility warning
This is a JSON WebSocket protocol. It is NOT compatible with the existing Godot WebSocketMultiplayerPeer / MultiplayerAPI RPC protocol. The browser game client must be adapted to JSON before using this lobby. Gameplay replication is not implemented.
