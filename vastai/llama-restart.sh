#!/usr/bin/env bash
# użycie: ./llama-restart.sh [id] [parametry llama-server...]
# bez parametrów: używa LLAMA_ARGS z konfiguracji instancji
ROOT=${ROOT:-$(dirname "$(realpath "${BASH_SOURCE[0]}")")}
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/instance.sh"
ARGS=${*:-$LLAMA_ARGS}

echo "restart llama-server: $ARGS"
ssh "${SSH_OPTS[@]}" -p "$SSH_PORT" "root@$SSH_HOST" bash -s <<EOF
for p in /proc/[0-9]*; do [ -r \$p/cmdline ] && grep -qa '[l]lama-server' \$p/cmdline && kill \${p#/proc/}; done
sleep 5
cd /app && nohup ./llama-server -hf $HF_MODEL --host 127.0.0.1 --port $PORT $ARGS > /tmp/llama.log 2>&1 < /dev/null &
EOF

echo "czekam na model..."
for _ in $(seq 90); do
  curl -sf "http://127.0.0.1:$PORT/v1/models" >/dev/null && { echo "gotowe: http://127.0.0.1:$PORT"; exit 0; }
  sleep 5
done
echo "model nie odpowiada, zobacz log: ./ssh.sh $INST tail -n 30 /tmp/llama.log" >&2
exit 1

