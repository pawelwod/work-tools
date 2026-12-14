#!/usr/bin/env bash
# Instalacja SkyPilot + Vast.ai (CLI/SDK) na Ubuntu 26.04 przez pipx
# - osobny użytkownik systemowy "skypilot" (pipx instaluje w jego home)
# - usługa systemd (skypilot-api) startująca razem z kontenerem/systemem
# - na końcu "sky check"
#
# Użycie:
#   sudo VAST_API_KEY=twoj_klucz ./install-skypilot.sh
#   sudo GIT_REPO=https://github.com/skypilot-org/skypilot.git ./install-skypilot.sh
#   sudo GIT_REPO=https://github.com/skypilot-org/skypilot.git@moja-galaz ./install-skypilot.sh
#   (bez @moja-galaz używana jest domyślna gałąź repozytorium)
#   (bez VAST_API_KEY skrypt zapyta interaktywnie; Enter = pomiń)
#
# Opcjonalne zmienne: SKY_USER, PY_BIN (np. python3.12), API_HOST, GIT_REPO
set -euo pipefail

SKY_USER="${SKY_USER:-skypilot}"
SKY_HOME="/var/lib/skypilot"
PIPX_HOME="$SKY_HOME/.local/share/pipx"
PIPX_BIN_DIR="$SKY_HOME/.local/bin"
PY_BIN="${PY_BIN:-python3}"        # jeśli SkyPilot nie zainstaluje się na nowym Pythonie: PY_BIN=python3.12
API_HOST="${API_HOST:-127.0.0.1}"  # 0.0.0.0 tylko za reverse proxy / z autoryzacją!
GIT_REPO="${GIT_REPO:-}"
SERVICE="skypilot-api"

[[ $EUID -eq 0 ]] || { echo "Uruchom jako root (sudo)." >&2; exit 1; }
cd /

# Uruchamia polecenie jako użytkownik skypilot z ustawionym pipx
as_sky() {
  sudo -u "$SKY_USER" -H env \
    "PIPX_HOME=$PIPX_HOME" \
    "PIPX_BIN_DIR=$PIPX_BIN_DIR" \
    "PATH=$PIPX_BIN_DIR:/usr/local/bin:/usr/bin:/bin" \
    "$@"
}

if [[ -d /run/systemd/system ]] && systemctl is-active --quiet "$SERVICE"; then
  echo ">>> Usługa $SERVICE jest uruchomiona. Co zrobić z klastrami SkyPilot?"
  if [[ ! -t 0 ]]; then
    echo "BŁĄD: wymagana jest interaktywna sesja, aby wybrać działanie dla klastrów." >&2
    exit 1
  fi

  echo "  1) Przerwij instalację"
  echo "  2) Zatrzymaj wszystkie instancje (sky stop -a)"
  echo "  3) Zniszcz wszystkie instancje (sky down -a)"
  echo "  4) Pomiń — pozostaw instancje bez zmian"
  if ! read -r -p "Wybór [1-4]: " cluster_action; then
    echo "BŁĄD: nie udało się odczytać wyboru." >&2
    exit 1
  fi

  case "$cluster_action" in
    1)
      echo "Przerwano instalację."
      exit 1
      ;;
    2)
      as_sky sky stop -a
      ;;
    3)
      as_sky sky down -a
      ;;
    4)
      echo "Pozostawiam instancje bez zmian."
      ;;
    *)
      echo "BŁĄD: nieprawidłowy wybór '$cluster_action'; wpisz 1, 2, 3 lub 4." >&2
      exit 1
      ;;
  esac

  echo ">>> Zatrzymuję usługę $SERVICE przed reinstalacją"
  systemctl stop "$SERVICE"
fi

echo ">>> Zależności systemowe"
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends \
  ca-certificates curl git openssh-client rsync socat netcat-openbsd sudo \
  python3 python3-venv pipx

echo ">>> Użytkownik $SKY_USER"
if ! id "$SKY_USER" &>/dev/null; then
  useradd --system --create-home --home-dir "$SKY_HOME" \
    --shell /bin/bash --comment "SkyPilot service" "$SKY_USER"
fi
install -d -m 750 -o "$SKY_USER" -g "$SKY_USER" "$SKY_HOME"

if [[ -n "$GIT_REPO" ]]; then
  echo ">>> SkyPilot + Vast.ai z repozytorium: $GIT_REPO"
  GIT_REPO_URL="$GIT_REPO"
  [[ "$GIT_REPO_URL" == git+* ]] || GIT_REPO_URL="git+$GIT_REPO_URL"
  as_sky pipx install --force --python "$PY_BIN" "skypilot[vast] @ $GIT_REPO_URL"
else
  echo ">>> SkyPilot + Vast.ai przez pipx"
  as_sky pipx install --force --python "$PY_BIN" "skypilot[vast]"
fi
as_sky pipx install --force --python "$PY_BIN" vastai   # CLI 'vastai'

echo ">>> Klucz API Vast.ai"
if [[ -z "${VAST_API_KEY:-}" && -t 0 ]]; then
  read -rsp "Klucz API Vast.ai (Enter = pomiń): " VAST_API_KEY || true
  echo
fi
if [[ -n "${VAST_API_KEY:-}" ]]; then
  install -d -m 700 -o "$SKY_USER" -g "$SKY_USER" \
    "$SKY_HOME/.config" "$SKY_HOME/.config/vastai"
  KEY_FILE="$SKY_HOME/.config/vastai/vast_api_key"
  ( umask 077; printf '%s' "$VAST_API_KEY" > "$KEY_FILE" )
  chown "$SKY_USER:$SKY_USER" "$KEY_FILE"
  chmod 600 "$KEY_FILE"
else
  echo "Pominięto. Później: sudo vastai set api-key <KLUCZ>"
fi

echo ">>> Skróty sky / vastai (uruchamiają się jako $SKY_USER)"
for bin in sky vastai; do
  if [[ -x "$PIPX_BIN_DIR/$bin" ]]; then
    cat > "/usr/local/bin/$bin" <<EOF
#!/usr/bin/env bash
exec sudo -u $SKY_USER -H $PIPX_BIN_DIR/$bin "\$@"
EOF
    chmod 755 "/usr/local/bin/$bin"
  fi
done

echo ">>> Usługa systemd: $SERVICE"
cat > "/etc/systemd/system/$SERVICE.service" <<EOF
[Unit]
Description=SkyPilot API server
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=$SKY_USER
Group=$SKY_USER
WorkingDirectory=$SKY_HOME
Environment=HOME=$SKY_HOME
Environment=PATH=$PIPX_BIN_DIR:/usr/local/bin:/usr/bin:/bin
ExecStart=$PIPX_BIN_DIR/sky api start --deploy --foreground --host $API_HOST
Restart=on-failure
RestartSec=5
TimeoutStopSec=30

[Install]
WantedBy=multi-user.target
EOF

if [[ -d /run/systemd/system ]]; then
  systemctl daemon-reload
  systemctl enable --now "$SERVICE"

  echo ">>> Czekam na API server..."
  for _ in $(seq 1 30); do
    curl -fsS "http://127.0.0.1:46580/api/health" >/dev/null 2>&1 && break
    sleep 2
  done

  echo ">>> sky check"
  as_sky sky check || true
else
  echo "UWAGA: brak działającego systemd – usługa nie została uruchomiona." >&2
fi

cat <<EOF

Gotowe.
  Status:     systemctl status $SERVICE
  Logi:       journalctl -u $SERVICE -f
  Dashboard:  http://$API_HOST:46580
  Użycie:     sudo sky check   |   sudo sky launch zadanie.yaml
EOF