#!/usr/bin/env bash
# użycie: ./instance-pull.sh [-i|--instance <instancja>] -- <plik_lub_katalog_na_instancji> [cel_lokalny, domyślnie ./]
ROOT=${ROOT:-$(dirname "$(realpath "${BASH_SOURCE[0]}")")}
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/instance.sh"
[ "${#CMD_ARGS[@]}" -gt 0 ] || { echo "użycie: $0 [-i|--instance <instancja>] -- <plik> [cel_lokalny]" >&2; exit 1; }
pull_file "${CMD_ARGS[@]}"
