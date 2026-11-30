const http = require("node:http");
const { WebSocketServer, WebSocket } = require("ws");
const crypto = require("node:crypto");
const PORT = Number(process.env.PORT || 10000);
const rooms = new Map(), peerRooms = new Map();
const MAX_PLAYERS = 4;

const server = http.createServer((req, res) => {
  if (req.url === "/" || req.url === "/health") {
    res.writeHead(200, {"content-type":"application/json","cache-control":"no-store"});
    return res.end(JSON.stringify({ok:true,service:"shadow-heist-server",rooms:rooms.size}));
  }
  res.writeHead(404, {"content-type":"application/json"});
  res.end(JSON.stringify({ok:false,error:"Not found"}));
});
const wss = new WebSocketServer({server, path:"/"});
function send(ws, data) { if (ws.readyState === WebSocket.OPEN) ws.send(JSON.stringify(data)); }
function code6() {
  const chars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
  let code;
  do { code = Array.from({length:6},()=>chars[crypto.randomInt(chars.length)]).join(""); } while (rooms.has(code));
  return code;
}
function snapshot(room) {
  return {code:room.code,ownerId:room.ownerId,state:room.state,
    players:[...room.players.values()].map(p=>({id:p.id,name:p.name,isOwner:p.id===room.ownerId}))};
}
function broadcast(room) {
  const data = {type:"room_updated",room:snapshot(room)};
  for (const p of room.players.values()) send(p.ws,data);
}
function leave(id) {
  const code=peerRooms.get(id); if(!code) return;
  peerRooms.delete(id);
  const room=rooms.get(code); if(!room) return;
  room.players.delete(id);
  if(!room.players.size) { rooms.delete(code); return; }
  if(room.ownerId===id) room.ownerId=room.players.keys().next().value;
  broadcast(room);
}
function error(ws,message) { send(ws,{type:"error",message}); }

wss.on("connection",ws=>{
  const id=crypto.randomUUID(); ws.playerId=id; ws.playerName="Player";
  send(ws,{type:"connected",playerId:id,message:"Connected to Shadow Heist lobby."});
  ws.on("message",raw=>{
    let msg; try { msg=JSON.parse(raw.toString()); } catch { return error(ws,"Send JSON messages."); }
    switch(msg.type) {
      case "set_name":
        ws.playerName=String(msg.name||"Player").trim().slice(0,20)||"Player";
        send(ws,{type:"name_set",name:ws.playerName}); break;
      case "create_room": {
        leave(id); const code=code6();
        const room={code,ownerId:id,state:"lobby",players:new Map()};
        room.players.set(id,{id,name:ws.playerName,ws}); rooms.set(code,room); peerRooms.set(id,code);
        send(ws,{type:"room_created",room:snapshot(room)}); break;
      }
      case "join_room": {
        const code=String(msg.code||"").trim().toUpperCase(), room=rooms.get(code);
        if(!room) return error(ws,"Room not found.");
        if(room.state!=="lobby") return error(ws,"Match already started.");
        if(room.players.size>=MAX_PLAYERS) return error(ws,"Room full (maximum 4 players).");
        leave(id); room.players.set(id,{id,name:ws.playerName,ws}); peerRooms.set(id,code); broadcast(room); break;
      }
      case "leave_room": leave(id); send(ws,{type:"left_room"}); break;
      case "start_match": {
        const room=rooms.get(peerRooms.get(id));
        if(!room) return error(ws,"You are not in a room.");
        if(room.ownerId!==id) return error(ws,"Only the room owner can start.");
        room.state="starting"; broadcast(room); break;
      }
      case "ping": send(ws,{type:"pong",time:Date.now()}); break;
      default: error(ws,"Unknown message type.");
    }
  });
  ws.on("close",()=>leave(id)); ws.on("error",()=>leave(id));
});
server.listen(PORT,"0.0.0.0",()=>{
  console.log(`Shadow Heist HTTP + WebSocket server listening on 0.0.0.0:${PORT}`);
  console.log(`Health check available at /health`);
  console.log("JSON lobby only; gameplay replication is not implemented.");
});
