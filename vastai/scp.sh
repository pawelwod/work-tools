#!/usr/bin/env bash
# użycie: ./scp.sh [id] <plik_lub_katalog> [cel_na_instancji, domyślnie /root/]
ROOT=${ROOT:-$(dirname "$(realpath "${BASH_SOURCE[0]}")")}
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/instance.sh"
[ -n "${1:-}" ] || { echo "użycie: $0 [id] <plik> [cel]" >&2; exit 1; }
exec scp "${SSH_OPTS[@]}" -P "$SSH_PORT" -r "$1" "root@$SSH_HOST:${2:-/root/}"

