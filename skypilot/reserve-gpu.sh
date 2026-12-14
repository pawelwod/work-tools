#!/usr/bin/env bash
set -euo pipefail

CLUSTER=coder
API_KEY="${API_KEY:-$(openssl rand -hex 16)}"

cleanup() {
  trap - EXIT
  echo ">>> Zwalniam maszynę $CLUSTER..."
  sky down -y "$CLUSTER" || echo "UWAGA: sky down nie powiodło się, sprawdź: sky status"
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

echo "API key: $API_KEY"
sky launch -y -d -c "$CLUSTER" gpu-v100.yaml --env API_KEY="$API_KEY" "$@"

ssh -N -L 8000:127.0.0.1:8000 \
  -o ServerAliveInterval=30 -o ServerAliveCountMax=3 \
  -o ExitOnForwardFailure=yes "$CLUSTER"

