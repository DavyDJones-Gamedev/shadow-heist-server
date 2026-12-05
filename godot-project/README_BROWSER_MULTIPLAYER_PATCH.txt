BROWSER MULTIPLAYER CLIENT PATCH

The browser Join button is now enabled and expects a WebSocket URL:
  wss://your-multiplayer-server.example

The browser's Play Offline Campaign button remains local/offline.
Desktop builds continue to use ENet/UDP as before.

IMPORTANT: this is only the browser client transport preparation. There is no
multiplayer server in this package yet, so entering a made-up URL will not work.
A dedicated Godot server must be implemented and deployed before browser players
can join online rooms. See server-notes/WEB_MULTIPLAYER_MIGRATION_STATUS.md.

After opening this project in Godot 4.7.2, review the modified main.gd and run
Project > Tools > GDScript > Check (or run the project) to validate it in your
installed editor. Then re-export the Web preset to website/game/.
