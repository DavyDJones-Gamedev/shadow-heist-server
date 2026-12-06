
const http = require("http");
const { WebSocketServer, WebSocket } = require("ws");
const crypto = require("crypto");

const PORT = Number(process.env.PORT || 10000);
const MAX_PLAYERS = 4;

const rooms = new Map();


const server = http.createServer((req, res) => {
  const requestPath = new URL(req.url, "http://localhost").pathname;

  console.log("HTTP REQUEST:", requestPath);

  if (requestPath === "/" || requestPath === "/health") {
    res.writeHead(200, {
      "Content-Type": "application/json"
    });

    res.end(JSON.stringify({
      ok: true,
      service: "shadow-heist-lobby",
      rooms: rooms.size
    }));

    return;
  }

  res.writeHead(404, {
    "Content-Type": "text/plain"
  });

  res.end("Not found");
});

  res.writeHead(404);
  res.end("Not found");
});


  res.writeHead(404);
  res.end("Not found");
});

const wss = new WebSocketServer({ noServer: true });

function send(ws, data) {
  if (ws.readyState === WebSocket.OPEN) {
    ws.send(JSON.stringify(data));
  }
}

function makeCode() {
  const alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
  let code;

  do {
    code = "";
    for (let i = 0; i < 6; i++) {
      code += alphabet[crypto.randomInt(alphabet.length)];
    }
  } while (rooms.has(code));

  return code;
}

function roomSnapshot(room) {
  return {
    code: room.code,
    ownerId: room.ownerId,
    state: room.state,
    players: room.players.map(p => ({
      id: p.id,
      name: p.name,
      isOwner: p.id === room.ownerId
    }))
  };
}

function broadcastRoom(room, type = "room_updated") {
  const message = {
    type,
    room: roomSnapshot(room)
  };

  for (const player of room.players) {
    send(player.ws, message);
  }
}

function leaveRoom(player) {
  if (!player.roomCode) return;

  const room = rooms.get(player.roomCode);
  player.roomCode = null;

  if (!room) return;

  room.players = room.players.filter(p => p.id !== player.id);

  if (room.players.length === 0) {
    rooms.delete(room.code);
    return;
  }

  if (room.ownerId === player.id) {
    room.ownerId = room.players[0].id;
  }

  broadcastRoom(room);
}

function handleMessage(player, msg) {
  switch (msg.type) {
    case "set_name":
      player.name = String(msg.name || "Player").slice(0, 24);
      break;

    case "create_room": {
      leaveRoom(player);

      const code = makeCode();
      const room = {
        code,
        ownerId: player.id,
        state: "lobby",
        players: [player]
      };

      rooms.set(code, room);
      player.roomCode = code;

      send(player.ws, {
        type: "room_created",
        room: roomSnapshot(room)
      });
      break;
    }

    case "join_room": {
      const code = String(msg.code || "").trim().toUpperCase();
      const room = rooms.get(code);

      if (!room) {
        send(player.ws, {
          type: "error",
          message: "Room not found."
        });
        break;
      }

      if (room.state !== "lobby") {
        send(player.ws, {
          type: "error",
          message: "That match has already started."
        });
        break;
      }

      if (!room.players.some(p => p.id === player.id) &&
          room.players.length >= MAX_PLAYERS) {
        send(player.ws, {
          type: "error",
          message: "Room is full."
        });
        break;
      }

      leaveRoom(player);

      room.players.push(player);
      player.roomCode = code;

      broadcastRoom(room);
      break;
    }

    case "leave_room":
      leaveRoom(player);
      send(player.ws, { type: "left_room" });
      break;

    case "start_match": {
      const room = rooms.get(player.roomCode);

      if (!room || room.ownerId !== player.id) {
        send(player.ws, {
          type: "error",
          message: "Only the room owner can start."
        });
        break;
      }

      room.state = "starting";
      broadcastRoom(room);
      break;
    }

    default:
      send(player.ws, {
        type: "error",
        message: "Unknown lobby message."
      });
  }
}

wss.on("connection", ws => {
  const player = {
    id: crypto.randomUUID(),
    name: "Player",
    roomCode: null,
    ws
  };

  send(ws, {
    type: "connected",
    playerId: player.id
  });

  ws.on("message", data => {
    try {
      const msg = JSON.parse(data.toString());
      handleMessage(player, msg);
    } catch {
      send(ws, {
        type: "error",
        message: "Invalid message."
      });
    }
  });

  ws.on("close", () => leaveRoom(player));
});

server.on("upgrade", (req, socket, head) => {
  wss.handleUpgrade(req, socket, head, ws => {
    wss.emit("connection", ws, req);
  });
});

server.listen(PORT, "0.0.0.0", () => {
  console.log("SHADOW_HEIST_JSON_LOBBY_READY port=" + PORT);
});
