FROM mcr.microsoft.com/devcontainers/base:ubuntu

ARG INSTALL_FIREFOX=true

ENV DEBIAN_FRONTEND=noninteractive \
    NOVNC_PORT=6080

RUN dpkg --add-architecture i386 \
    && if [ -f /etc/apt/sources.list.d/ubuntu.sources ]; then \
        sed -i '/^Components:/ { /multiverse/! s/$/ multiverse/; }' /etc/apt/sources.list.d/ubuntu.sources; \
    elif [ -f /etc/apt/sources.list ]; then \
        sed -i '/^deb / { /multiverse/! s/$/ multiverse/; }' /etc/apt/sources.list; \
    fi \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        dbus \
        dbus-x11 \
        ffmpeg \
        fonts-dejavu-core \
        libasound2t64 \
        libasound2-plugins \
        libgl1-mesa-dri \
        libgl1-mesa-dri:i386 \
        mesa-vulkan-drivers \
        mesa-vulkan-drivers:i386 \
        novnc \
        pulseaudio \
        pulseaudio-utils \
        python3 \
        tigervnc-standalone-server \
        tigervnc-tools \
        xfce4 \
        xfce4-goodies \
        wget \
    && apt-get install -y --install-recommends steam-installer \
    && rm -rf /var/lib/apt/lists/* \
    && if [ "$INSTALL_FIREFOX" = "true" ]; then \
        mkdir -p /opt/firefox \
        && curl -fsSL "https://download.mozilla.org/?product=firefox-latest&os=linux64&lang=en-US" -o /tmp/firefox.tar.xz \
        && tar -xJf /tmp/firefox.tar.xz -C /opt/firefox --strip-components=1 \
        && ln -sf /opt/firefox/firefox /usr/local/bin/firefox; \
    fi

COPY .devcontainer/start-desktop.sh \
     .devcontainer/audio-receiver.py \
     .devcontainer/audio-receiver.html \
     .devcontainer/ipad-transfer.py \
     .devcontainer/stream-desktop-audio.sh \
     /opt/vus/.devcontainer/
COPY blitz-entrypoint.sh /usr/local/bin/vus-blitz-entrypoint

RUN chmod +x /usr/local/bin/vus-blitz-entrypoint \
    && chmod +x /opt/vus/.devcontainer/start-desktop.sh \
    && chmod +x /opt/vus/.devcontainer/stream-desktop-audio.sh

EXPOSE 6080
ENTRYPOINT ["/usr/local/bin/vus-blitz-entrypoint"]
