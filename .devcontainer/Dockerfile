cat << 'EOF' > .devcontainer/Dockerfile
FROM https://microsoft.com

ENV DEBIAN_FRONTEND=noninteractive

# Exclude docs, man pages, and non-English locales before installing packages
RUN printf 'path-exclude=/usr/share/doc/*\npath-exclude=/usr/share/man/*\npath-exclude=/usr/share/locale/*\npath-include=/usr/share/locale/en*\n' \
    > /etc/dpkg/dpkg.cfg.d/01_nodoc

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        dbus \
        dbus-x11 \
        libasound2t64 \
        libasound2-plugins \
        ffmpeg \
        fonts-dejavu-core \
        libgl1-mesa-dri \
        mesa-vulkan-drivers \
        novnc \
        pulseaudio \
        pulseaudio-utils \
        tigervnc-standalone-server \
        tigervnc-tools \
        xfce4 \
        xfce4-terminal \
        wget \
    && mkdir -p /opt/firefox \
    && curl -fsSL "https://mozilla.org" -o /tmp/firefox.tar.xz \
    && tar -xJf /tmp/firefox.tar.xz -C /opt/firefox --strip-components=1 \
    && ln -sf /opt/firefox/firefox /usr/local/bin/firefox \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*
EOF
