#!/usr/bin/env bash
# użycie: ./instance-push.sh [-i|--instance <instancja>] -- <plik_lub_katalog> [cel_na_instancji, domyślnie /root/]
ROOT=${ROOT:-$(dirname "$(realpath "${BASH_SOURCE[0]}")")}
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/instance.sh"
[ "${#CMD_ARGS[@]}" -gt 0 ] || { echo "użycie: $0 [-i|--instance <instancja>] -- <plik> [cel]" >&2; exit 1; }
push_file "${CMD_ARGS[@]}"

