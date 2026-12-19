#!/usr/bin/env bash
# użycie: ./ssh_tunel.sh up|down [id]
ROOT=${ROOT:-$(dirname "$(realpath "${BASH_SOURCE[0]}")")}
shift
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/instance.sh"

# Call the tunnel creation function with all arguments
create_tunnel "$@"