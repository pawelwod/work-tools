#!/usr/bin/env bash
# użycie: ./llama-restart.sh [id] [parametry llama-server...]
# bez parametrów: używa LLAMA_ARGS z konfiguracji instancji

DIR=$(dirname "$(realpath "${BASH_SOURCE[0]}")")
ROOT=${ROOT:-$DIR}
source "$DIR/instance.sh"
export QUIET=1

ARGS=${*:-$LLAMA_ARGS}

echo "restart llama-server: $ARGS"
"$DIR/ssh.sh" "$INST" "pkill -f '[l]lama-server'; sleep 3"
"$DIR/ssh.sh" "$INST" "cd /app && nohup ./llama-server -hf $HF_MODEL --host 127.0.0.1 --port $PORT $ARGS > /tmp/llama.log 2>&1 < /dev/null &"

echo "czekam na model..."
if ! wait_for 90 model_ready; then
	echo "model nie odpowiada, zobacz log: ./ssh.sh $INST tail -n 30 /tmp/llama.log" >&2
	exit 1
fi
echo "gotowe: http://127.0.0.1:$PORT"
