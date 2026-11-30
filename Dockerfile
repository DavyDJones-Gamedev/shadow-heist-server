
FROM debian:bookworm-slim

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates curl unzip libfontconfig1 libx11-6 \
    libxext6 libxrender1 libxinerama1 libxcursor1 \
    libxrandr2 libxi6 libgl1 libpulse0 \
    && rm -rf /var/lib/apt/lists/*

RUN curl -fL \
    "https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_linux.x86_64.zip" \
    -o /tmp/godot.zip \
    && unzip /tmp/godot.zip -d /tmp/godot \
    && mv /tmp/godot/Godot_v4.7.2-stable_linux.x86_64 /usr/local/bin/godot \
    && chmod +x /usr/local/bin/godot \
    && rm -rf /tmp/godot /tmp/godot.zip

WORKDIR /app

COPY . .

EXPOSE 10000

CMD ["godot", "--headless", "--path", "/app", "--audio-driver", "Dummy"]
