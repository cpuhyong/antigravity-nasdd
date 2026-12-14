#!/usr/bin/env bash
set -euo pipefail

export HOME="/home/agy"
export DBUS_SESSION_BUS_ADDRESS="unix:path=/tmp/agy-dbus/bus"
export AGY_CLI_DISABLE_AUTO_UPDATE="true"
export TERM="${TERM:-xterm-256color}"

TMUX_SESSION="${AGY_TMUX_SESSION:-remote-control}"
RC_NAME="${AGY_RC_NAME:-nasdd-antigravity}"
ENABLE_RC="${AGY_ENABLE_REMOTE_CONTROL:-true}"
WORKSPACE_DIR="${AGY_WORKSPACE_DIR:-/workspace}"

DBUS_PID=""
STOP_REQUESTED=0

log() {
  printf '[%s] [antigravity-entrypoint] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"
}

cleanup() {
  STOP_REQUESTED=1
  log "Received shutdown signal, stopping cleanly..."
  tmux kill-session -t "${TMUX_SESSION}" 2>/dev/null || true
  if [ -n "${DBUS_PID}" ] && kill -0 "${DBUS_PID}" 2>/dev/null; then
    kill "${DBUS_PID}" 2>/dev/null || true
  fi
  exit 0
}
trap cleanup SIGTERM SIGINT

# 1. Ensure persistent directories and sane permissions
mkdir -p "${HOME}/.gemini/config" \
         "${HOME}/.gemini/antigravity-cli" \
         "${HOME}/.local/share/keyrings" \
         "${HOME}/.config" \
         "${WORKSPACE_DIR}"
chmod 0700 "${HOME}/.local/share/keyrings" || true

# 2. Configure tmux defaults if not already customized
if [ ! -f "${HOME}/.tmux.conf" ]; then
  cat > "${HOME}/.tmux.conf" <<'EOF'
set -g mouse on
set -g history-limit 50000
set -g default-terminal "tmux-256color"
set -g status-interval 5
set -g update-environment "DBUS_SESSION_BUS_ADDRESS AGY_CLI_DISABLE_AUTO_UPDATE TERM LANG LC_ALL"
EOF
fi

# 3. Bootstrap headless plain-text default keyring once (avoids interactive GUI password prompts)
KEYRING_DIR="${HOME}/.local/share/keyrings"
if [ ! -f "${KEYRING_DIR}/default" ] && [ ! -f "${KEYRING_DIR}/Default_keyring.keyring" ]; then
  log "Initializing persistent headless keyring at ${KEYRING_DIR}..."
  printf 'Default_keyring' > "${KEYRING_DIR}/default"
  cat > "${KEYRING_DIR}/Default_keyring.keyring" <<'EOF'
[keyring]
display-name=Default keyring
ctime=0
mtime=0
lock-on-idle=false
lock-after=false
EOF
  chmod 0600 "${KEYRING_DIR}/default" "${KEYRING_DIR}/Default_keyring.keyring"
fi

# 4. Persist Remote Control hostname preference in ~/.gemini/config/config.json
CFG_FILE="${HOME}/.gemini/config/config.json"
if [ -n "${RC_NAME}" ]; then
  if [ -f "${CFG_FILE}" ] && jq empty "${CFG_FILE}" >/dev/null 2>&1; then
    tmp_cfg="$(mktemp)"
    jq --arg name "${RC_NAME}" '.cliRemoteControlHostname = $name' "${CFG_FILE}" > "${tmp_cfg}" && mv "${tmp_cfg}" "${CFG_FILE}"
  elif [ ! -f "${CFG_FILE}" ]; then
    jq -n --arg name "${RC_NAME}" '{cliRemoteControlHostname: $name}' > "${CFG_FILE}"
  fi
fi

# 5. Start shared session D-Bus daemon on fixed socket path
rm -rf /tmp/agy-dbus
mkdir -p /tmp/agy-dbus
chmod 0700 /tmp/agy-dbus

dbus-daemon --session --address="${DBUS_SESSION_BUS_ADDRESS}" --nofork --nopidfile &
DBUS_PID=$!

for _ in $(seq 1 50); do
  [ -S /tmp/agy-dbus/bus ] && break
  sleep 0.1
done

if [ ! -S /tmp/agy-dbus/bus ]; then
  log "FATAL: D-Bus session socket failed to initialize."
  exit 1
fi

# 6. Start gnome-keyring-daemon attached to the shared D-Bus session
eval "$(gnome-keyring-daemon --daemonize --replace --components=secrets 2>/dev/null || true)"
export GNOME_KEYRING_CONTROL="${GNOME_KEYRING_CONTROL:-}"

log "Antigravity CLI version: $(agy --version)"
log "Shared D-Bus ready at ${DBUS_SESSION_BUS_ADDRESS}"

# 7. Mode 3 Supervisor: auto-start & keep Remote Control alive once OAuth login is present
WAITING_LOGGED=0

start_remote_control() {
  log "Starting tmux session '${TMUX_SESSION}' with 'agy --remote-control' in ${WORKSPACE_DIR}..."
  tmux new-session -d -s "${TMUX_SESSION}" -c "${WORKSPACE_DIR}" \
    "DBUS_SESSION_BUS_ADDRESS='${DBUS_SESSION_BUS_ADDRESS}' AGY_CLI_DISABLE_AUTO_UPDATE=true exec agy --remote-control"
  sleep 4
  if tmux has-session -t "${TMUX_SESSION}" 2>/dev/null; then
    log "Remote Control tmux session '${TMUX_SESSION}' is active."
    # Print any Remote Control URL if visible in pane
    tmux capture-pane -p -t "${TMUX_SESSION}" 2>/dev/null | grep -E 'antigravity\.google\.com|Hostname:|Remote control' | head -n 5 | while IFS= read -r line; do
      log "RC: ${line}"
    done || true
  fi
}

while [ "${STOP_REQUESTED}" -eq 0 ]; do
  if ! kill -0 "${DBUS_PID}" 2>/dev/null; then
    log "D-Bus daemon exited unexpectedly; restarting container..."
    exit 1
  fi

  if [ "${ENABLE_RC}" = "true" ]; then
    if agy login --status >/dev/null 2>&1; then
      WAITING_LOGGED=0
      if ! tmux has-session -t "${TMUX_SESSION}" 2>/dev/null; then
        start_remote_control
      fi
    else
      if [ "${WAITING_LOGGED}" -eq 0 ]; then
        log "Not signed in yet. Run once to complete Google OAuth:"
        log "  docker exec -it antigravity agy login --no-browser"
        log "Container will automatically launch Remote Control once login succeeds."
        WAITING_LOGGED=1
      fi
    fi
  fi

  sleep 10 &
  wait $! || true
done
