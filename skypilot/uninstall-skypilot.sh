#!/usr/bin/env bash
# Usuwa SkyPilot i Vast.ai zainstalowane przez install-skypilot.sh.
# Współdzielone zależności systemowe pozostają zainstalowane.
#
# Użycie:
#   sudo ./uninstall-skypilot.sh
#   sudo SKY_USER=inna_nazwa ./uninstall-skypilot.sh
set -euo pipefail

SKY_USER="${SKY_USER:-skypilot}"
SKY_HOME="/var/lib/skypilot"
PIPX_HOME="$SKY_HOME/.local/share/pipx"
PIPX_BIN_DIR="$SKY_HOME/.local/bin"
SERVICE="skypilot-api"
SERVICE_FILE="/etc/systemd/system/$SERVICE.service"

[[ $EUID -eq 0 ]] || { echo "Uruchom jako root (sudo)." >&2; exit 1; }
cd /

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

  echo "  1) Przerwij odinstalowanie"
  echo "  2) Zatrzymaj wszystkie instancje (sky stop -a)"
  echo "  3) Zniszcz wszystkie instancje (sky down -a)"
  echo "  4) Pomiń — pozostaw instancje bez zmian"
  if ! read -r -p "Wybór [1-4]: " cluster_action; then
    echo "BŁĄD: nie udało się odczytać wyboru." >&2
    exit 1
  fi

  case "$cluster_action" in
    1)
      echo "Przerwano odinstalowanie."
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
fi

if [[ -d /run/systemd/system ]]; then
  if systemctl is-active --quiet "$SERVICE"; then
    echo ">>> Zatrzymuję usługę $SERVICE"
    systemctl stop "$SERVICE"
  fi
  if systemctl is-enabled --quiet "$SERVICE"; then
    echo ">>> Wyłączam usługę $SERVICE"
    systemctl disable "$SERVICE"
  fi
fi

if [[ -f "$SERVICE_FILE" ]]; then
  echo ">>> Usuwam usługę systemd $SERVICE"
  rm -f -- "$SERVICE_FILE"
  if [[ -d /run/systemd/system ]]; then
    systemctl daemon-reload
  fi
fi

if id "$SKY_USER" &>/dev/null; then
  for app in skypilot vastai; do
    if [[ -d "$PIPX_HOME/venvs/$app" ]]; then
      echo ">>> Usuwam pakiet pipx: $app"
      as_sky pipx uninstall "$app"
    fi
  done
fi

for bin in sky vastai; do
  wrapper="/usr/local/bin/$bin"
  if [[ -f "$wrapper" ]] && cmp -s "$wrapper" <(
    printf '#!/usr/bin/env bash\nexec sudo -u %s -H %s/%s "$@"\n' \
      "$SKY_USER" "$PIPX_BIN_DIR" "$bin"
  ); then
    echo ">>> Usuwam skrót $wrapper"
    rm -f -- "$wrapper"
  elif [[ -e "$wrapper" ]]; then
    echo "UWAGA: pozostawiam $wrapper, ponieważ nie odpowiada skrótowi utworzonemu przez instalator." >&2
  fi
done

if [[ -e "$SKY_HOME" ]]; then
  remove_data="n"
  if [[ -t 0 ]]; then
    if ! read -r -p "Usunąć dane z $SKY_HOME (oraz konto $SKY_USER, jeśli używa tego katalogu domowego), w tym klucze API? [y/N] " answer; then
      echo "BŁĄD: nie udało się odczytać wyboru." >&2
      exit 1
    fi
    case "$answer" in
      y|Y|yes|YES) remove_data="y" ;;
    esac
  fi

  if [[ "$remove_data" == "y" ]]; then
    echo ">>> Usuwam konto $SKY_USER i dane z $SKY_HOME"
    if id "$SKY_USER" &>/dev/null; then
      user_home="$(getent passwd "$SKY_USER" | cut -d: -f6)"
      if [[ "$user_home" == "$SKY_HOME" ]]; then
        userdel --remove "$SKY_USER"
      else
        echo "UWAGA: konto $SKY_USER ma inny katalog domowy ($user_home); pozostawiam konto i usuwam tylko $SKY_HOME." >&2
        rm -rf -- "$SKY_HOME"
      fi
    else
      rm -rf -- "$SKY_HOME"
    fi
  else
    echo "Pozostawiam konto $SKY_USER i dane w $SKY_HOME."
  fi
fi

cat <<EOF

Odinstalowano SkyPilot i Vast.ai.
  Współdzielone zależności systemowe pozostawiono.
EOF
