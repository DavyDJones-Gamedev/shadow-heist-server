# Shadow Heist — Dedicated WebSocket Gameplay Server (Phase 1)

This repository package contains the Godot 4.7.2 project plus a dedicated-server startup mode for a Render Docker Web Service.

## What this phase adds

- Starts the existing game simulation as a headless Godot process when launched with `--dedicated-server`.
- Binds a `WebSocketMultiplayerPeer` to `0.0.0.0:$PORT` (Render provides `PORT`; local fallback is 9081).
- Keeps the dedicated server as multiplayer peer ID 1 and does not count it as a human player.
- Adds the first connected player as lobby leader; only that player can request the server to start the campaign.
- Keeps the existing offline browser campaign path and existing Node.js lobby service separate.
- Supports one shared game lobby per running service instance, with up to four human players.

## Important limitations

This is an initial integration build, not a fully production-ready multiplayer release. It has not yet been compiled or runtime-tested in Godot in this packaging environment. Open the project in Godot 4.7.2 and run the GDScript check before deployment.

The current first phase uses one shared lobby per server instance. It does not yet provide room codes/multiple simultaneous rooms, authentication, reconnect/resume, server-side movement validation, anti-cheat/rate limiting, or production monitoring. The existing `rpc_input` still accepts a client-reported position; that must be hardened before public launch.

The project uses the same game script on server and clients so the existing RPC method names/signatures remain aligned. The first connected browser client is the room leader and sees the Start Mission button. The dedicated server itself is not a player.

## Local headless smoke test

From the repository root, with Godot 4.7.2 installed:

```bash
godot --headless --audio-driver Dummy --path godot-project -- --dedicated-server
```

The server should log `SHADOW_HEIST_GAME_SERVER_READY` and the port it is listening on.

## Deploy to Render

1. Create a Render **Web Service** from this repository.
2. Choose **Docker** as the runtime.
3. Leave the Dockerfile path as `./Dockerfile`.
4. Do not set a separate start command; the Dockerfile starts Godot.
5. Do not configure a health-check path for this first WebSocket-only test.
6. Deploy and inspect logs for `SHADOW_HEIST_GAME_SERVER_READY`.
7. Use the Render service URL in the browser game as `wss://YOUR-SERVICE.onrender.com`.

Do not replace or delete the existing `shadow-heist-server` Node.js lobby service. This dedicated gameplay service is separate.

## First acceptance test

- Open the deployed Web build on two separate browsers/devices.
- On both, choose Join Online Game and enter the new Render `wss://` URL.
- Confirm both players appear in the same lobby.
- The first connected player should see Start Mission; click it once.
- Confirm both clients enter the same mission and can see each other.

If the WebSocket handshake fails behind Render's proxy, capture the Render logs and browser console before changing any production deployment.
