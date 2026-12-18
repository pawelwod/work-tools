# wybiera instancję (numer jako pierwszy argument albo z listy) i wczytuje jej konfigurację
# używać przez: source "$ROOT/instance.sh" (bez argumentów, żeby shift działał na argumentach skryptu)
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
