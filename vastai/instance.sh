# wspólny include: funkcje czekania oraz wybór instancji (numer jako pierwszy argument albo z listy)
# używać przez: source "$DIR/instance.sh" (bez argumentów, żeby shift działał na argumentach skryptu)
# NO_INSTANCE=1 przed source: tylko funkcje, bez wyboru instancji (np. w vast-up.sh)

# wait_for <liczba_prób> <komenda...> - powtarza komendę co 10 s, aż się uda
wait_for() {
	for _ in $(seq "$1"); do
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

# create_tunnel <action> - creates or destroys SSH tunnel
create_tunnel() {
	local action="$1"
	local sock="$D/ssh.sock"
	
	if [ -z "$action" ]; then
		echo "Błąd: Brak akcji (up|down)" >&2
		return 1
	fi
	
	case "$action" in
		up)
			if [ -S "$sock" ]; then
				ssh -S "$sock" -O check x && exit 0
				rm -f "$sock"
			fi
			ssh -f -N -M -S "$sock" -o ExitOnForwardFailure=yes \
				-o ServerAliveInterval=15 -o ServerAliveCountMax=3 "${SSH_OPTS[@]}" \
				-L "0.0.0.0:$PORT:127.0.0.1:$PORT" -p "$SSH_PORT" "root@$SSH_HOST"
			return $?
			;;
		down)
			ssh -S "$sock" -O exit x
			return $?
			;;
		*)
			echo "Błąd: Nieznana akcja $action. Użycie: $0 up|down" >&2
			return 1
			;;
	esac
}

if [ -n "${NO_INSTANCE:-}" ]; then
	return
fi

if [[ "${1:-}" =~ ^[0-9]+$ ]]; then
  INST=$1; shift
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
SSH_OPTS=(-o UserKnownHostsFile="$D/known_hosts" -o StrictHostKeyChecking=accept-new)
[ -n "${QUIET:-}" ] && return
echo "instancja $INST: root@$SSH_HOST:$SSH_PORT, tunel 127.0.0.1:$PORT, model ${HF_MODEL:-?}, conf: $D/conf" >&2