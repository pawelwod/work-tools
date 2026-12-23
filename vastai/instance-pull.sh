#!/usr/bin/env bash
# użycie: ./instance-pull.sh [-i|--instance <instancja>] -- <plik_lub_katalog_na_instancji> [cel_lokalny, domyślnie ./]
ROOT=${ROOT:-$(dirname "$(realpath "${BASH_SOURCE[0]}")")}
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/instance.sh"

if [[ "${#CMD_ARGS[@]}" -lt 1 ]]; then
	echo "użycie: $0 [-i|--instance <instancja>] -- <plik> [cel_lokalny]" >&2;
	exit 1;
fi

pull_file "${CMD_ARGS[@]}"
