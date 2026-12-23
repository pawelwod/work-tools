#!/usr/bin/env bash
# użycie: ./ssh_tunel.sh [-i|--instance <id>] up|down
ROOT=${ROOT:-$(dirname "$(realpath "${BASH_SOURCE[0]}")")}
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/instance.sh"

manage_ssh_tunnel "${CMD_ARGS[@]}"