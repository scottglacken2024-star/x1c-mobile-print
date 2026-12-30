FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive \
    PYTHONUNBUFFERED=1 \
    ORCA_VERSION=2.5.5 \
    ORCA_SLICER_BIN=/opt/orcaslicer/squashfs-root/AppRun \
    ORCA_PROFILE_ROOT=/opt/orcaslicer/profiles/BBL \
    HOME=/home/user

RUN apt-get update && apt-get install -y --no-install-recommends \
    python3 \
    python3-pip \
    python3-venv \
    curl \
    ca-certificates \
    xvfb \
    libglu1-mesa \
    libgl1 \
    libegl1 \
    libgtk-3-0t64 \
    libwebkit2gtk-4.1-0 \
    libxkbcommon0 \
    libnss3 \
    libasound2t64 \
    libgomp1 \
    libgstreamer1.0-0 \
    libgstreamer-plugins-base1.0-0 \
    libdbus-1-3 \
    libatk1.0-0t64 \
    libatk-bridge2.0-0t64 \
    libcups2t64 \
    libdrm2 \
    libgbm1 \
    libpango-1.0-0 \
    libcairo2 \
    libsecret-1-0 \
    libnotify4 \
    libx11-xcb1 \
    libxcb-cursor0 \
    libxcb-icccm4 \
    libxcb-image0 \
    libxcb-keysyms1 \
    libxcb-render-util0 \
    libxcb-shape0 \
    libxcb-xinerama0 \
    libxcb-xkb1 \
    libxkbcommon-x11-0 \
    libfontconfig1 \
    libfreetype6 \
    libbz2-1.0 \
    libfuse2t64 \
    libxcomposite1 \
    libxdamage1 \
    libxfixes3 \
    libxrandr2 \
    libxtst6 \
    && rm -rf /var/lib/apt/lists/*

# Download and extract OrcaSlicer AppImage into /opt/orcaslicer/squashfs-root
RUN mkdir -p /opt/orcaslicer && cd /opt/orcaslicer && \
    curl -fSL "https://github.com/OrcaSlicer/OrcaSlicer/releases/download/v${ORCA_VERSION}/OrcaSlicer_Linux_AppImage_Ubuntu2404_V${ORCA_VERSION}.AppImage" \
      -o OrcaSlicer.AppImage && \
    chmod +x OrcaSlicer.AppImage && \
    ./OrcaSlicer.AppImage --appimage-extract && \
    rm -f OrcaSlicer.AppImage && \
    chmod -R a+rX /opt/orcaslicer/squashfs-root

# Download raw JSON profiles for BBL (AppImage v2.5.5 compiles them into BBL.opc)
RUN mkdir -p /opt/orcaslicer/profiles && \
    curl -fSL "https://github.com/OrcaSlicer/OrcaSlicer/archive/refs/tags/v${ORCA_VERSION}.tar.gz" | \
    tar -xz -C /opt/orcaslicer/profiles --strip-components=3 --wildcards \
      "OrcaSlicer-${ORCA_VERSION}/resources/profiles/BBL/*" && \
    chmod -R a+rX /opt/orcaslicer/profiles

# Verify no missing shared libraries for the OrcaSlicer binary
RUN LD_LIBRARY_PATH=/opt/orcaslicer/squashfs-root/lib/orca-runtime:/opt/orcaslicer/squashfs-root/bin \
    ldd /opt/orcaslicer/squashfs-root/bin/orca-slicer | tee /tmp/orca-ldd.txt && \
    ! grep -q "not found" /tmp/orca-ldd.txt && \
    rm -f /tmp/orca-ldd.txt

# Install Python dependencies into an isolated venv
COPY requirements.txt /app/requirements.txt
RUN python3 -m venv /opt/venv && \
    /opt/venv/bin/pip install --no-cache-dir --upgrade pip && \
    /opt/venv/bin/pip install --no-cache-dir -r /app/requirements.txt

# Copy application code
WORKDIR /app
COPY profiles.py slicer.py app.py /app/

# Create non-root user (UID 1000) required by Hugging Face Spaces
RUN (id -u 1000 >/dev/null 2>&1 || useradd -m -u 1000 -s /bin/bash user) && \
    mkdir -p /home/user/.config /home/user/.cache /app && \
    chown -R 1000:1000 /home/user /app

USER 1000
EXPOSE 7860

CMD ["/opt/venv/bin/uvicorn", "app:app", "--host", "0.0.0.0", "--port", "7860"]
