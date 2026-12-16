#!/usr/bin/env bash
cd "$(dirname "$0")"
INST=${1:-}
if [ -z "$INST" ]; then
  shopt -s nullglob
  LIST=(instances/*/)
  [ ${#LIST[@]} -gt 0 ] || { echo "brak instancji"; exit 0; }
  LIST=("${LIST[@]#instances/}")
  LIST=("${LIST[@]%/}")
  select INST in "${LIST[@]}"; do [ -n "$INST" ] && break; done
  [ -n "$INST" ] || exit 1
fi
D="instances/$INST"
[ -z "${LOG_ACTIVE:-}" ] && [ -d "$D" ] && exec > >(tee -a "$D/log") 2>&1
ssh -S "$D/ssh.sock" -O exit x || true
vastai destroy instance "$INST" -y || exit
echo "zniszczona: $INST"
if [ -d "$D" ]; then mkdir -p destroyed; mv "$D" destroyed/; fi
