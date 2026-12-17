#!/usr/bin/env bash
set -euo pipefail

if [[ -f /etc/os-release ]]; then
  . /etc/os-release
fi

export HOME="${HOME:-/root}"
export USER="${USER:-root}"
export DISPLAY=:1
export LIBGL_ALWAYS_SOFTWARE=1
export XAUTHORITY="${XAUTHORITY:-$HOME/.Xauthority}"

workspace_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
novnc_port="${NOVNC_PORT:-6080}"

if ! [[ "$novnc_port" =~ ^[0-9]+$ ]] \
  || (( 10#$novnc_port < 1 || 10#$novnc_port > 65535 )); then
  echo "NOVNC_PORT must be a port number between 1 and 65535; got: $novnc_port" >&2
  exit 1
fi

case "${ID:-}" in
  ubuntu|debian)
    ;;
  *)
    echo "Unsupported container image: ${PRETTY_NAME:-unknown}. Rebuild this workspace inside the Ubuntu dev container configured in .devcontainer/devcontainer.json." >&2
    exit 1
    ;;
esac

system_bus_socket="/run/dbus/system_bus_socket"

run_root() {
  if command -v sudo >/dev/null 2>&1; then
    sudo "$@"
  else
    "$@"
  fi
}

dbus_cmd() {
  if command -v dbus-send >/dev/null 2>&1; then
    dbus-send --system --type=method_call --print-reply --dest=org.freedesktop.DBus / org.freedesktop.DBus.ListNames
  fi
}

system_bus_is_running() {
  [[ -S "$system_bus_socket" ]] \
    && dbus_cmd >/dev/null 2>&1
}

if command -v dbus-daemon >/dev/null 2>&1; then
  if ! system_bus_is_running; then
    run_root rm -f "$system_bus_socket" /run/dbus/pid 2>/dev/null || true
    if getent passwd messagebus >/dev/null 2>&1; then
      run_root install -d -o messagebus -g messagebus /run/dbus
    else
      run_root install -d -m 755 /run/dbus
    fi
    run_root dbus-daemon --system --fork
  fi
else
  echo "D-Bus is not installed in this container. Rebuild the dev container with the Ubuntu desktop image." >&2
  exit 1
fi

for attempt in {1..10}; do
  system_bus_is_running && break
  sleep 1
done

if ! system_bus_is_running; then
  echo "D-Bus system bus is not responding at $system_bus_socket" >&2
  exit 1
fi

if ! command -v pulseaudio >/dev/null 2>&1 || ! command -v pactl >/dev/null 2>&1; then
  echo "PulseAudio is not installed. Rebuild the dev container with the desktop audio packages." >&2
  exit 1
fi

if ! pulseaudio --check >/dev/null 2>&1; then
  pulseaudio --start --exit-idle-time=-1
fi

if ! pactl list short sinks | awk '$2 == "browser_audio" { found = 1 } END { exit !found }'; then
  pactl load-module module-null-sink sink_name=browser_audio sink_properties=device.description=Browser_Audio >/dev/null
fi
pactl set-default-sink browser_audio

if ! command -v ffmpeg >/dev/null 2>&1; then
  echo "FFmpeg is not installed. Rebuild the dev container with the desktop audio packages." >&2
  exit 1
fi

if ! curl --fail --silent http://127.0.0.1:6082/health >/dev/null; then
  nohup python3 "$workspace_dir/.devcontainer/audio-receiver.py" \
    --port 6082 \
    --upstream http://127.0.0.1:6081/audio.mp3 \
    > "$HOME/.desktop-audio-receiver.log" 2>&1 &
fi

audio_receiver_ready=false
for attempt in {1..10}; do
  if curl --fail --silent http://127.0.0.1:6082/health >/dev/null; then
    audio_receiver_ready=true
    break
  fi
  sleep 1
done

if [[ "$audio_receiver_ready" != true ]]; then
  if [[ -f "$HOME/.desktop-audio-receiver.log" ]]; then
    printf '%s\n' "--- $HOME/.desktop-audio-receiver.log ---" >&2
    tail -n 80 "$HOME/.desktop-audio-receiver.log" >&2
  fi
  echo "The desktop audio receiver did not become ready on port 6082" >&2
  exit 1
fi

if ! pgrep -f '[s]tream-desktop-audio.sh' >/dev/null; then
  nohup bash "$workspace_dir/.devcontainer/stream-desktop-audio.sh" \
    > "$HOME/.desktop-audio.log" 2>&1 &
fi

vnc_dir="$HOME/.vnc"
mkdir -p "$vnc_dir"
mkdir -p "$(dirname "$XAUTHORITY")"
touch "$XAUTHORITY"

if [[ ! -s "$vnc_dir/passwd" ]]; then
  printf '%s' "${VNC_PASSWORD:-vscode}" | vncpasswd -f > "$vnc_dir/passwd"
  chmod 600 "$vnc_dir/passwd"
fi

cat > "$vnc_dir/xstartup" <<'EOF'
#!/bin/sh
unset SESSION_MANAGER
unset DBUS_SESSION_BUS_ADDRESS
exec dbus-launch --exit-with-session startxfce4
EOF
chmod +x "$vnc_dir/xstartup"

display_lock="/tmp/.X1-lock"
display_socket="/tmp/.X11-unix/X1"
run_root mkdir -p /tmp/.X11-unix
run_root chmod 1777 /tmp/.X11-unix

if [[ -f "$display_lock" ]]; then
  lock_pid="$(tr -dc '0-9' < "$display_lock" || true)"
  if [[ -z "$lock_pid" ]] || ! kill -0 "$lock_pid" 2>/dev/null; then
    rm -f "$display_lock" "$display_socket"
  fi
elif [[ -S "$display_socket" ]] && ! pgrep -f '[X]tigervnc.*:1' >/dev/null; then
  rm -f "$display_socket"
fi

if ! command -v Xtigervnc >/dev/null 2>&1; then
  echo "Xtigervnc is not installed. Rebuild the dev container from the Ubuntu-based desktop image." >&2
  exit 1
fi

vnc_backend_is_running() {
  timeout 2 bash -c '
    exec 3<>/dev/tcp/127.0.0.1/5901
    IFS= read -r -N 12 banner <&3
    [[ "$banner" == RFB* ]]
  ' >/dev/null 2>&1
}

vnc_log="$vnc_dir/${HOSTNAME:-$(uname -n)}:1.log"
vnc_geometry="${VNC_GEOMETRY:-1600x900}"
vnc_depth="${VNC_DEPTH:-24}"

if ! pgrep -f '[X]tigervnc.*:1' >/dev/null; then
  nohup Xtigervnc :1 \
    -extension DRI3 \
    -geometry "$vnc_geometry" \
    -depth "$vnc_depth" \
    -localhost \
    -rfbport 5901 \
    -SecurityTypes VncAuth \
    -rfbauth "$vnc_dir/passwd" \
    > "$vnc_log" 2>&1 &
  vnc_pid=$!

  vnc_started=false
  for attempt in {1..30}; do
    if [[ -S "$display_socket" ]] && vnc_backend_is_running; then
      vnc_started=true
      break
    fi
    if ! kill -0 "$vnc_pid" 2>/dev/null; then
      break
    fi
    sleep 1
  done

  if [[ "$vnc_started" != true ]]; then
    if [[ -f "$vnc_log" ]]; then
      printf '%s\n' "--- $vnc_log ---" >&2
      tail -n 80 "$vnc_log" >&2
    fi
    echo "Xtigervnc did not start on display :1 (port 5901)" >&2
    exit 1
  fi

  nohup env \
    DISPLAY=:1 \
    LIBGL_ALWAYS_SOFTWARE=1 \
    XAUTHORITY="$XAUTHORITY" \
    "$vnc_dir/xstartup" \
    > "$vnc_dir/xstartup.log" 2>&1 &
fi

compositor_configured=false
for attempt in {1..30}; do
  if DISPLAY=:1 xfconf-query -c xfwm4 -p /general/use_compositing -s false >/dev/null 2>&1; then
    compositor_configured=true
    break
  fi
  sleep 1
done

if [[ "$compositor_configured" != true ]]; then
  echo "Could not disable XFCE compositing for the TigerVNC desktop" >&2
  exit 1
fi

if [[ -x /usr/share/novnc/utils/novnc_proxy ]]; then
  if ! pgrep -f "[n]ovnc_proxy.*--listen[[:space:]]${novnc_port}([[:space:]]|$)" >/dev/null; then
    nohup /usr/share/novnc/utils/novnc_proxy \
      --listen "$novnc_port" \
      --vnc 127.0.0.1:5901 \
      > "$HOME/.novnc.log" 2>&1 &
  fi
else
  echo "noVNC is not installed. Rebuild the container with the desktop stack installed." >&2
  exit 1
fi

transfer_dir="$HOME/iPad-Transfers"
if mountpoint -q /mnt/device-storage; then
  transfer_dir="/mnt/device-storage/iPad-Transfers"
fi
if ! mkdir -p "$transfer_dir"; then
  echo "Could not create the iPad transfer directory: $transfer_dir" >&2
  exit 1
fi
if [[ ! -w "$transfer_dir" ]]; then
  echo "The iPad transfer directory is not writable: $transfer_dir" >&2
  exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
  echo "Python 3 is required for the iPad file-transfer page." >&2
  exit 1
fi

if ! curl --fail --silent http://127.0.0.1:8080/health >/dev/null; then
  nohup python3 "$workspace_dir/.devcontainer/ipad-transfer.py" \
    --directory "$transfer_dir" \
    --port 8080 \
    > "$HOME/.ipad-transfer.log" 2>&1 &
fi

transfer_ready=false
for attempt in {1..10}; do
  if curl --fail --silent http://127.0.0.1:8080/health >/dev/null; then
    transfer_ready=true
    break
  fi
  sleep 1
done

if [[ "$transfer_ready" != true ]]; then
  if [[ -f "$HOME/.ipad-transfer.log" ]]; then
    printf '%s\n' "--- $HOME/.ipad-transfer.log ---" >&2
    tail -n 80 "$HOME/.ipad-transfer.log" >&2
  fi
  echo "The iPad file-transfer page did not become ready on port 8080" >&2
  exit 1
fi

mkdir -p "$HOME/.local/share/applications"
rm -f "$HOME/.config/environment.d/vus-proxy.conf"
if command -v systemctl >/dev/null 2>&1 \
  && systemctl --user show-environment >/dev/null 2>&1; then
  systemctl --user unset-environment http_proxy https_proxy HTTP_PROXY HTTPS_PROXY
fi

cat > "$HOME/.local/share/applications/vus-firefox.desktop" <<EOF
[Desktop Entry]
Name=VUS Firefox (Direct)
Comment=Firefox using the desktop's direct internet connection
Exec=env MOZ_DISABLE_CONTENT_SANDBOX=1 MOZ_DISABLE_GMP_SANDBOX=1 /usr/local/bin/firefox --new-instance --no-remote %u
Terminal=false
Type=Application
Categories=Network;WebBrowser;
StartupNotify=true
EOF
chmod +x "$HOME/.local/share/applications/vus-firefox.desktop"

for attempt in {1..30}; do
  if curl --fail --silent "http://127.0.0.1:$novnc_port/vnc.html" >/dev/null \
    && vnc_backend_is_running; then
    exit 0
  fi
  sleep 1
done

for log in "$vnc_dir"/*.log "$HOME/.novnc.log"; do
  if [[ -f "$log" ]]; then
    printf '%s\n' "--- $log ---" >&2
    tail -n 80 "$log" >&2
  fi
done
echo "The noVNC page on port $novnc_port or TigerVNC backend did not become ready" >&2
exit 1
