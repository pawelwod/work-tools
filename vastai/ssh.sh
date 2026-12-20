#!/usr/bin/env bash
# użycie: ./ssh.sh [id] [komenda...]
ROOT=${ROOT:-$(dirname "$(realpath "${BASH_SOURCE[0]}")")}
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/instance.sh"
ssh_cmd "${CMD_ARGS[@]}"

