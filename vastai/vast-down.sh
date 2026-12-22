#!/usr/bin/env bash

#
# TODO:
# Refactor vast-down.sh to use instance.sh for instance selection and SSH tunnel management.
# Move LOG_ACTIVE logic to instance.sh to avoid duplication.
#

ROOT=${ROOT:-$(dirname "$(realpath "${BASH_SOURCE[0]}")")}
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/instance.sh"

manage_ssh_tunnel down
vastai destroy instance "$INST" -y || exit
echo "zniszczona: $INST"
if [[ -d "$D" ]]; then
	mkdir -p instances/destroyed 
	mv "$D" instances/destroyed/
fi