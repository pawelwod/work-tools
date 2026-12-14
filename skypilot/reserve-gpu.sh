#!/usr/bin/env bash
set -euo pipefail

CLUSTER=coder
API_KEY="${API_KEY:-}"
YAML=
SKY_ARGS=()

usage() {
  cat <<EOF
Usage: ${0##*/} --yaml FILE [--cluster NAME] [--api_key KEY] [SKY_LAUNCH_ARGS...]

Options:
  --cluster NAME  SkyPilot cluster name (default: coder)
  --api_key KEY   API key (defaults to API_KEY or a generated value)
  --yaml FILE     YAML task file (required)
  -h, --help      Show this usage information
EOF
}

missing_value() {
  echo "Error: $1 requires a value." >&2
  usage >&2
  exit 2
}

while (($#)); do
  case "$1" in
    -h|--help)
      usage
      exit 0
      ;;
    --cluster)
      (($# >= 2)) || missing_value --cluster
      CLUSTER=$2
      shift 2
      ;;
    --cluster=*)
      CLUSTER=${1#*=}
      shift
      ;;
    --api_key)
      (($# >= 2)) || missing_value --api_key
      API_KEY=$2
      shift 2
      ;;
    --api_key=*)
      API_KEY=${1#*=}
      shift
      ;;
    --yaml)
      (($# >= 2)) || missing_value --yaml
      YAML=$2
      shift 2
      ;;
    --yaml=*)
      YAML=${1#*=}
      shift
      ;;
    --)
      shift
      SKY_ARGS+=("$@")
      break
      ;;
    *)
      SKY_ARGS+=("$1")
      shift
      ;;
  esac
done

if [[ -z "$YAML" ]]; then
  echo "Error: --yaml is required." >&2
  usage >&2
  exit 2
fi

if [[ -z "$API_KEY" ]]; then
  API_KEY=$(openssl rand -hex 16)
fi

cleanup() {
  trap - EXIT
  echo ">>> Zwalniam maszynę $CLUSTER..."
  sky down -y "$CLUSTER" || echo "UWAGA: sky down nie powiodło się, sprawdź: sky status"
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

echo "API key: $API_KEY"
sky launch -y -d -c "$CLUSTER" "$YAML" --env API_KEY="$API_KEY" "${SKY_ARGS[@]}"

ssh -N -L 8000:127.0.0.1:8000 \
  -o ServerAliveInterval=30 -o ServerAliveCountMax=3 \
  -o ExitOnForwardFailure=yes "$CLUSTER"

