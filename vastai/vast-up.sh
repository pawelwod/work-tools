#!/usr/bin/env bash

#
# vast-up.sh - uruchamia instancję VAST AI z modelem i ustawia tunel SSH do portu serwera modelu.
# $1 - plik modelu
#

set -euo pipefail
MODEL=${1:?użycie: $0 <plik konfiguracyjny>}
MODEL=$(realpath "$MODEL")

BL=$(realpath -m "${VAST_BLACKLIST:-vast-blacklist.txt}")

cd "$(dirname "$0")"

source "$MODEL"
NAME=$(basename "$MODEL" .conf)
MAX_TB_COST=${MAX_TB_COST:-8}   # maks. koszt transferu w $/TB (liczba całkowita)

wait_for() { 
	for _ in $(seq "$1"); do 
		"${@:2}" && return 0; 
		sleep 10; 
	done; 
	return 1; 
}

instance_running() {
	[ "$(vastai show instance "$INST" --raw | jq -r .actual_status)" = running ]; 
}

model_ready() {
	curl -sSf "http://127.0.0.1:$PORT/v1/models" && echo;
}

ssh_tunel_up() {
	ssh -f -N -M -S "$D/ssh.sock" -o ExitOnForwardFailure=yes \
		-o ServerAliveInterval=15 -o ServerAliveCountMax=3 \
		-o UserKnownHostsFile="$D/known_hosts" -o StrictHostKeyChecking=accept-new \
		-L "0.0.0.0:$PORT:127.0.0.1:$PORT" -p "$SSH_PORT" "root@$SSH_HOST"
}

QUERY="num_gpus=1 \
 verified=True \
 rentable=True \
 reliability>0.98 \
 direct_port_count>=2 \
 inet_down>=300 cuda_vers>=12.0 \
 gpu_ram>=$MIN_VRAM \
 disk_space>=$DISK \
 dph<=$MAX_PRICE \
 gpu_name in [$GPU_NAMES]"

ONSTART="cd /app && nohup ./llama-server \
 -hf $HF_MODEL \
 --host 127.0.0.1 --port $PORT \
 $LLAMA_ARGS > /tmp/llama.log 2>&1 \
 & echo $(base64 -w0 watchdog.sh) | base64 -d > /root/watchdog.sh; \
 nohup bash -x /root/watchdog.sh ${WATCHDOG_MIN:-10} > /tmp/watchdog.log 2>&1 &"

INST=""
touch "$BL"
OFFERS=()
while IFS=$'\t' read -r id mid down up; do
  grep -qx "$mid" "$BL" && continue
  if (( down > MAX_TB_COST || up > MAX_TB_COST )); then
    echo "odrzucona oferta $id: transfer do $down/$up \$/TB (w dół/w górę), limit $MAX_TB_COST" >&2
    continue
  fi
  OFFERS+=("$id")
  (( ${#OFFERS[@]} < 5 )) || break
done < <(vastai search offers "$QUERY" -o 'dph+' --raw | jq -r '.[] | [.id, .machine_id, ((.inet_down_cost // 0) * 1000 | ceil), ((.inet_up_cost // 0) * 1000 | ceil)] | @tsv')
for OFFER in "${OFFERS[@]}"; do
  INST=$(vastai create instance "$OFFER" --image "$IMAGE" --disk "$DISK" --label "vastllm-$NAME" \
         --ssh --direct --onstart-cmd "$ONSTART" --raw | jq -r '.new_contract // empty') || INST=""
  [ -n "$INST" ] && break
done
[ -n "$INST" ] || { echo "żadna oferta nie przyjęła wynajmu" >&2; exit 1; }

D="instances/active/$INST"
mkdir -p instances/active
mkdir "$D"
exec > >(tee -a "$D/log") 2>&1
# Export for vast-down.sh to know it's already logging.'
export LOG_ACTIVE=1

echo "instancja $INST, log: $D/log"
trap '[ -n "${OK:-}" ] || { echo "błąd, niszczę $INST"; ./vast-down.sh "$INST"; }' EXIT
cp "$MODEL" "$D/conf"

wait_for 60 instance_running

URL=$(vastai ssh-url "$INST")
HP=${URL#ssh://*@}
SSH_HOST=${HP%:*}
SSH_PORT=${HP##*:}

echo "SSH_HOST=$SSH_HOST" >> "$D/conf" 
echo "SSH_PORT=$SSH_PORT" >> "$D/conf"

wait_for 30 ssh_tunel_up
wait_for 90 model_ready
OK=1
echo "gotowe: http://127.0.0.1:$PORT"
