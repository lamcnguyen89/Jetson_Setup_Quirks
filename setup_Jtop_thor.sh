#!/usr/bin/bash
# Setup jtop in a root-owned venv at /opt/jtop with Thor edits applied
# Intended for Ubuntu 24.04 (JetPack 7.x base)

set -euo pipefail

JTOP_ROOT="/opt/jtop"
VENV_DIR="$JTOP_ROOT/venv"
REPO_DIR="$JTOP_ROOT/jetson_stats"
SERVICE_PATH="/etc/systemd/system/jtop.service"
REPO_URL="https://github.com/rbonghi/jetson_stats.git"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PATCH_SCRIPT="$SCRIPT_DIR/patch_thor_jp7_in_repo.sh"

need_root() {
  if [[ "$(id -u)" != "0" ]]; then
    echo "Please run as root (e.g., sudo bash $0)"
    exit 1
  fi
}

log() { echo -e "\e[1;32m==>\e[0m $*"; }
warn() { echo -e "\e[1;33m[warn]\e[0m $*"; }
info() { echo -e "\e[1;34m[info]\e[0m $*"; }

install_prereqs() {
  log "Installing prerequisites (python3.12-venv, git)…"
  apt-get update -y
  # Prefer python3.12-venv (Noble default); fallback to python3-venv if needed
  if ! apt-get install -y python3.12-venv git; then
    warn "python3.12-venv not found; trying python3-venv"
    apt-get install -y python3-venv git
  fi
}

create_venv() {
  log "Creating root-owned venv at $VENV_DIR"
  mkdir -p "$JTOP_ROOT"
  if [[ ! -d "$VENV_DIR" ]]; then
    python3 -m venv "$VENV_DIR"
  else
    info "Venv already exists: $VENV_DIR"
  fi
  "$VENV_DIR/bin/python" -m pip install --upgrade pip setuptools wheel
}

clone_repo() {
  log "Cloning jetson_stats into $REPO_DIR"
  if [[ -d "$REPO_DIR/.git" ]]; then
    info "Repo exists, pulling latest…"
    git -C "$REPO_DIR" fetch --all --tags
    git -C "$REPO_DIR" reset --hard origin/master
  else
    git clone --depth=1 "$REPO_URL" "$REPO_DIR"
  fi
}

install_python_fixes() {
  log "Checking upstream Thor support and applying compatibility fixes"
  bash "$PATCH_SCRIPT" "$REPO_DIR"
}

install_package() {
  log "Installing jetson_stats into the venv"
  "$VENV_DIR/bin/python" -m pip install --no-cache-dir -U "$REPO_DIR"
}

install_nvml() {
  set -euo pipefail
  log "Installing NVML bindings (pynvml) into the venv"

  : "${VENV_DIR:?VENV_DIR must be set (e.g. /opt/jtop/venv)}"
  local py="$VENV_DIR/bin/python"
  if [[ ! -x "$py" ]]; then
    echo "ERROR: $py not found/executable" >&2
    return 1
  fi

  "$py" -m pip install -U nvidia-ml-py
}

install_service() {
  log "Installing systemd service at $SERVICE_PATH"
  cat >"$SERVICE_PATH" <<'EOF'
# Jetson Stats (jtop) systemd unit using root-owned venv at /opt/jtop/venv
[Unit]
Description=Jetson Stats (jtop)
After=network.target multi-user.target

[Service]
Environment="JTOP_SERVICE=True"
Type=simple
ExecStart=/opt/jtop/venv/bin/jtop --force
Restart=on-failure
RestartSec=10s
TimeoutStartSec=30s
TimeoutStopSec=30s

[Install]
WantedBy=multi-user.target
EOF

  # Wrapper so `sudo jtop` works nicely from PATH
  log "Installing /usr/local/bin/jtop wrapper"
  install -m 0755 -o root -g root /dev/stdin /usr/local/bin/jtop <<'EOF'
#!/bin/sh
exec /opt/jtop/venv/bin/jtop "$@"
EOF

  # Create system group (ok if it already exists)
  groupadd --system jtop 2>/dev/null || true

  log "Reloading/Enabling/Restarting service"
  systemctl daemon-reload
  systemctl enable jtop.service
  if ! systemctl restart jtop.service || ! systemctl is-active --quiet jtop.service; then
    systemctl status jtop.service --no-pager || true
    journalctl -u jtop.service -n 50 --no-pager || true
    return 1
  fi
  log "jtop.service is active"
}

show_summary() {
  echo
  log "Done."
  echo "Quick checks:"
  echo "  systemctl status jtop.service --no-pager"
  echo "  journalctl -u jtop --no-pager -e"
  echo
  echo "Run interactively with:"
  echo "  sudo jtop"
}

main() {
  need_root
  [[ -r "$PATCH_SCRIPT" ]] || {
    echo "ERROR: Missing companion script $PATCH_SCRIPT" >&2
    exit 1
  }
  install_prereqs
  create_venv
  clone_repo
  install_python_fixes
  install_package
  install_nvml
  install_service
  show_summary
}

main "$@"
