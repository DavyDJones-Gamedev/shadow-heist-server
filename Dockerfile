
# Shadow Heist dedicated Godot WebSocket server
FROM debian:bookworm-slim

ARG GODOT_VERSION=4.7.2
ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates curl unzip libfontconfig1 libx11-6 libxcursor1 \
    libxinerama1 libxrandr2 libxi6 libgl1 libasound2 libpulse0 \
    libudev1 libdbus-1-3 libxkbcommon0 libwayland-client0 \
    libwayland-cursor0 libwayland-egl1 libdecor-0-0 \
    && rm -rf /var/lib/apt/lists/*

RUN curl -fL "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_linux.x86_64.zip" \
    -o /tmp/godot.zip \
    && unzip -q /tmp/godot.zip -d /usr/local/bin \
    && rm /tmp/godot.zip \
    && mv /usr/local/bin/Godot_v${GODOT_VERSION}-stable_linux.x86_64 /usr/local/bin/godot \
    && chmod +x /usr/local/bin/godot

WORKDIR /app

COPY . /app/

# Import the actual Godot project
RUN /usr/local/bin/godot --headless --editor --path /app/godot-project --import --quit

EXPOSE 9081

CMD ["/usr/local/bin/godot", "--headless", "--audio-driver", "Dummy", "--path", "/app/godot-project", "--", "--dedicated-server"]
