#!/usr/bin/env bash

#
# vast-up.sh - uruchamia instancję VAST AI z modelem i ustawia tunel SSH do portu serwera modelu.
# $1 - plik modelu; opcjonalnie --no-liked
#

set -euo pipefail
MODEL=${1:?użycie: $0 <plik konfiguracyjny> [--no-liked]}
shift

LIKED=$(realpath -m "${VAST_LIKE_LIST:-like-list.txt}")
touch "$LIKED"
LIKED=(--liked-hosts "$LIKED")

while (($#)); do
  case "$1" in
    --no-liked) LIKED="" ;;
    *) echo "nieznany argument: $1" >&2; exit 2 ;;
  esac
  shift
done
MODEL=$(realpath "$MODEL")

BL=$(realpath -m "${VAST_BLACKLIST:-vast-blacklist.txt}")

cd "$(dirname "$0")"
ROOT=$PWD

source "$MODEL"
NAME=$(basename "$MODEL" .conf)
MAX_TB_COST=${MAX_TB_COST:-8}   # maks. koszt transferu w $/TB (liczba całkowita)

ONSTART="cd /app && nohup ./llama-server \
 -hf $HF_MODEL \
 --host 127.0.0.1 --port $PORT \
 $LLAMA_ARGS > /tmp/llama.log 2>&1 \
 & echo $(base64 -w0 watchdog.sh) | base64 -d > /root/watchdog.sh; \
 nohup bash -x /root/watchdog.sh ${WATCHDOG_MIN:-10} > /tmp/watchdog.log 2>&1 &"

INST=""
touch "$BL"

OFFERS_TMP=$(./vast-search-offers.py \
  --model-file "$MODEL" \
  --max-tb-price "$MAX_TB_COST" \
  --blacklist "$BL" \
  "${LIKED[@]}")
if [[ -z "$OFFERS_TMP" ]]; then
  echo "nie znaleziono żadnej oferty spełniającej wymagania" >&2
  exit 1
fi

mapfile -t OFFERS <<<"$OFFERS_TMP"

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
trap '[ -n "${OK:-}" ] || { echo "błąd, niszczę $INST"; ROOT="$ROOT" ./vast-down.sh "$INST"; }' EXIT
cp "$MODEL" "$D/conf"

# Now when $D is created and all stuff copied can source instance.sh to get the functions we need. 
# It won't prompt for instance selection as INST is set.
QUIET=1 source ./instance.sh

wait_for 60 instance_running

URL=$(vastai ssh-url "$INST")
HP=${URL#ssh://*@}
SSH_HOST=${HP%:*}
SSH_PORT=${HP##*:}

echo "SSH_HOST=$SSH_HOST" >> "$D/conf" 
echo "SSH_PORT=$SSH_PORT" >> "$D/conf"

wait_for 30 manage_ssh_tunnel up
wait_for "${READY_TRIES:-90}" model_ready
OK=1
echo "gotowe: http://127.0.0.1:$PORT"