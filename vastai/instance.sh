#
# Include this script in other scripts to provide common functions for managing Vast.ai instances.
# Environment variables used by this script:
#   INST - instance name ID
#   ROOT - root of configuration directory where "instances" directory is created. Must be set before sourcing this script.
#	D - path to the instance directory.
#

show_help() {
	echo "Użycie: $0 [-i|--instance <instancja>] --help -- [komenda...]"
	echo "  -i, --instance <instancja>  wybierz instancję (domyślnie z listy lub z \$INST)"
	echo "  -h, --help                   wyświetl tę pomoc"
	echo ""
}

# Parse arguments using getopt
# out: 
#   CMD_ARGS - array of command arguments after options
#   INST - instance name if provided via -i or --instance
parse_args() {
	SHORT='i:h'
	LONG='instance:,help'
	PARSSED=$(getopt --options=$SHORT --longoptions=$LONG --name "$0" -- "$@")

	if [ $? -ne 0 ]; then
		echo "Błąd: Niepoprawne argumenty" >&2
		exit 1
	fi

	eval set -- "$PARSSED"

	while true; do
		case "$1" in
			-i|--instance)
				INST="$2"
				shift 2
				;;
			-h|--help)
				show_help
				exit 0
				;;
			--)
				shift
				break
				;;
			*)
				echo "Błąd: Nieznany argument $1" >&2
				exit 1
				;;
		esac
	done
	
	CMD_ARGS=("$@")
}

# wait_for <liczba_prób> <komenda...> - powtarza komendę co 10 s, aż się uda
wait_for() {
	echo "Oczekiwanie na: ${@:2}" >&2
	echo "Limit $1 x 10 sekund ( $(( $1 * 10 )) )" >&2
	
	for attempt in $(seq "$1"); do
		echo "Próba $attempt z $1" >&2
		"${@:2}" && return 0
		sleep 10
	done
	return 1
}

instance_running() {
	[ "$(vastai show instance "$INST" --raw | jq -r .actual_status)" = running ]
}

model_ready() {
	curl -sSf "http://127.0.0.1:$PORT/v1/models" && echo
}

# SSH wrapper to be used in scripts to run commands on the selected instance
# ssh_cmd [command...] - runs a command over SSH on the selected instance
ssh_cmd() {
	ssh -F "$D/ssh_config" vast "$@"
}

# Push a file to the selected instance
# push_file <source> [destination] - transfers a file to the selected instance
# destination defaults to /root/ if not specified
push_file() {
	scp -F "$D/ssh_config" -r "$1" "vast:${2:-/root/}"
}

# Pull a file from the selected instance
# pull_file <source> [destination] - retrieves a remote file or directory locally
# destination defaults to ./ if not specified
pull_file() {
	scp -F "$D/ssh_config" -r "vast:$1" "${2:-./}"
}

# manage_ssh_tunnel <up|down> - creates or destroys SSH tunnel
manage_ssh_tunnel() {
	local action="$1"
	
	if [ -z "$action" ]; then
		echo "Błąd: Brak akcji (up|down)" >&2
		return 1
	fi
	
	case "$action" in
		up)
			if [ -S "$D/ssh.sock" ]; then
				ssh -F "$D/ssh_config" -O check vast && return 0
				rm -f "$D/ssh.sock"
			fi
			ssh -F "$D/ssh_config" -f -N -M -o ExitOnForwardFailure=yes \
				-L "0.0.0.0:$PORT:127.0.0.1:$PORT" vast
			return $?
			;;
		down)
			ssh -F "$D/ssh_config" -O exit vast
			return $?
			;;
		*)
			echo "Błąd: Nieznana akcja $action. Użycie: $0 up|down" >&2
			return 1
			;;
	esac
}

#
# Function to handle instance selection logic
# Prerequisite:
#   ROOT and INST is set
#	$ROOT/instances/active/$INST/conf is created
#
select_instance() {
	if [[ -n "$INST" ]]; then
		echo "Używam instancji INST=$INST"
	else
		shopt -s nullglob
		LIST=("$ROOT"/instances/active/*/)
		LIST=("${LIST[@]%/}")
		LIST=("${LIST[@]##*/}")
		[ ${#LIST[@]} -gt 0 ] || { echo "brak instancji" >&2; exit 1; }
		if [ ${#LIST[@]} -eq 1 ]; then
			INST=${LIST[0]}
		else
			PS3="Instancja: "; select INST in "${LIST[@]}"; do [ -n "$INST" ] && break; done
			[ -n "$INST" ] || exit 1
		fi
	fi
	
	D="$ROOT/instances/active/$INST"
	[ -d "$D" ] || { echo "brak instancji $INST w instances/active" >&2; exit 1; }

	source "$D/conf"

	if (( $(echo -n "$D/ssh.sock" | wc -c) > 104 )); then
		echo "Błąd: Ścieżka do socketa jest za długa." >&2
		exit 1
	fi
	
	if [[ ! -f "$D/ssh_config" ]]; then
		cat > "$D/ssh_config" <<-EOF
			Host vast
			    HostName $SSH_HOST
			    Port $SSH_PORT
			    User root
			    UserKnownHostsFile $D/known_hosts
			    StrictHostKeyChecking accept-new
			    ControlPath $D/ssh.sock
			    ServerAliveInterval 15
			    ServerAliveCountMax 3
			EOF
		
		chmod a=r,ug+w "$D/ssh_config"
	fi
	
	echo "instancja $INST: root@$SSH_HOST:$SSH_PORT, tunel 127.0.0.1:$PORT, model ${HF_MODEL:-?}, conf: $D/conf" >&2
}

parse_args "$@"

# Call the instance selection function. If INST is already set, it will use that;
# otherwise, it will check for a numeric argument or prompt the user to select an instance.

if ! ${NO_SELECT:-false}; then
	select_instance
fi