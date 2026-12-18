#!/usr/bin/env bash
# użycie: ./ssh_tunel.sh up|down [id]
ROOT=${ROOT:-$(dirname "$(realpath "${BASH_SOURCE[0]}")")}
ACTION=${1:?użycie: $0 up|down [id]}
shift
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/instance.sh"
SOCK="$D/ssh.sock"
case "$ACTION" in
  up)
    if [ -S "$SOCK" ]; then
      ssh -S "$SOCK" -O check x && exit 0
      rm -f "$SOCK"
    fi
    ssh -f -N -M -S "$SOCK" -o ExitOnForwardFailure=yes \
        -o ServerAliveInterval=15 -o ServerAliveCountMax=3 "${SSH_OPTS[@]}" \
        -L "0.0.0.0:$PORT:127.0.0.1:$PORT" -p "$SSH_PORT" "root@$SSH_HOST" ;;
  down) ssh -S "$SOCK" -O exit x ;;
  *) echo "użycie: $0 up|down [id]" >&2; exit 1 ;;
esac

