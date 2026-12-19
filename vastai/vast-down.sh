#!/usr/bin/env bash
#cd "$(dirname "$0")"
INST=${1:-}
if [ -z "$INST" ]; then
  shopt -s nullglob
  LIST=(instances/active/*/)
  [ ${#LIST[@]} -gt 0 ] || { echo "brak instancji"; exit 0; }
  LIST=("${LIST[@]#instances/active/}")
  LIST=("${LIST[@]%/}")
  select INST in "${LIST[@]}"; do [ -n "$INST" ] && break; done
  [ -n "$INST" ] || exit 1
fi
D="instances/active/$INST"
[ -z "${LOG_ACTIVE:-}" ] && [ -d "$D" ] && exec > >(tee -a "$D/log") 2>&1
source "./instance.sh"
ssh -S "$SSH_SOCK" -O exit x || true
vastai destroy instance "$INST" -y || exit
echo "zniszczona: $INST"
if [ -d "$D" ]; then mkdir -p instances/destroyed; mv "$D" instances/destroyed/; fi