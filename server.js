const http = require("http");
const { spawn } = require("child_process");
const httpProxy = require("http-proxy");

const PORT = Number(process.env.PORT || 10000);
const GODOT_PORT = 9081;

const proxy = httpProxy.createProxyServer({
  target: `ws://127.0.0.1:${GODOT_PORT}`,
  ws: true,
  changeOrigin: true
});

proxy.on("error", (err) => {
  console.error("WebSocket proxy error:", err.message);
});

const server = http.createServer((req, res) => {
  console.log("INCOMING HTTP REQUEST:", req.method, req.url);

const requestPath = new URL(req.url, "http://localhost").pathname;

  if (requestPath === "/" || requestPath === "/health") {
    res.writeHead(200, {
      "Content-Type": "application/json"
    });

    res.end(JSON.stringify({
      ok: true,
      service: "shadow-heist-game-server",
      port: PORT,
      godot_port: GODOT_PORT
    }));

    return;
  }

  res.writeHead(404, {
    "Content-Type": "text/plain"
  });

  res.end("Node server received request: " + req.url);
});

server.on("upgrade", (req, socket, head) => {
  console.log("INCOMING WEBSOCKET REQUEST:", req.url);
  proxy.ws(req, socket, head);
});

server.listen(PORT, "0.0.0.0", () => {
  console.log("SHADOW_HEIST_NODE_HTTP_READY port=" + PORT);

  const godot = spawn(
    "/usr/local/bin/godot",
    [
      "--headless",
      "--audio-driver", "Dummy",
      "--path", "/app/godot-project",
      "--",
      "--dedicated-server"
    ],
    {
      stdio: "inherit",
      env: {
        ...process.env,
        GODOT_WS_PORT: String(GODOT_PORT)
      }
    }
  );

  godot.on("exit", (code) => {
    console.error("Godot server exited:", code);
    process.exit(code || 1);
  });
});
