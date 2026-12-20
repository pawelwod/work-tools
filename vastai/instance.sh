# wspólny include: funkcje czekania oraz wybór instancji (numer jako pierwszy argument albo z listy)
# używać przez: source "$DIR/instance.sh" (bez argumentów, żeby shift działał na argumentach skryptu)
# NO_INSTANCE=1 przed source: tylko funkcje, bez wyboru instancji (np. w vast-up.sh)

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
	ssh "${SSH_OPTS[@]}" -p "$SSH_PORT" "root@$SSH_HOST" "$@"
}

# Push a file to the selected instance
# push_file <source> [destination] - transfers a file to the selected instance
push_file() {
	scp "${SSH_OPTS[@]}" -P "$SSH_PORT" -r "$1" "root@$SSH_HOST:${2:-/root/}"
}

# Pull a file from the selected instance
# pull_file <source> [destination] - retrieves a remote file or directory locally
pull_file() {
	scp "${SSH_OPTS[@]}" -P "$SSH_PORT" -r "root@$SSH_HOST:$1" "${2:-./}"
}

# manage_ssh_tunnel <action> - creates or destroys SSH tunnel
manage_ssh_tunnel() {
	local action="$1"
	
	if [ -z "$action" ]; then
		echo "Błąd: Brak akcji (up|down)" >&2
		return 1
	fi
	
	case "$action" in
		up)
			if [ -S "$SSH_SOCK" ]; then
				ssh -S "$SSH_SOCK" -O check x && return 0
				rm -f "$SSH_SOCK"
			fi
			ssh -f -N -M -S "$SSH_SOCK" -o ExitOnForwardFailure=yes \
				-o ServerAliveInterval=15 -o ServerAliveCountMax=3 "${SSH_OPTS[@]}" \
				-L "0.0.0.0:$PORT:127.0.0.1:$PORT" -p "$SSH_PORT" "root@$SSH_HOST"
			return $?
			;;
		down)
			ssh -S "$SSH_SOCK" -O exit x
			return $?
			;;
		*)
			echo "Błąd: Nieznana akcja $action. Użycie: $0 up|down" >&2
			return 1
			;;
	esac
}

# Function to handle instance selection logic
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
	SSH_SOCK="$D/ssh.sock"
	SSH_OPTS=(-o UserKnownHostsFile="$D/known_hosts" -o StrictHostKeyChecking=accept-new)
	[ -n "${QUIET:-}" ] && return
	echo "instancja $INST: root@$SSH_HOST:$SSH_PORT, tunel 127.0.0.1:$PORT, model ${HF_MODEL:-?}, conf: $D/conf" >&2
}

parse_args "$@"
# Call the instance selection function. If INST is already set, it will use that;
# otherwise, it will check for a numeric argument or prompt the user to select an instance.
select_instance
