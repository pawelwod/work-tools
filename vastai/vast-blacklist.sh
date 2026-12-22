#!/usr/bin/env bash
set -euo pipefail

BL=$(realpath -m "${VAST_BLACKLIST:-vast-blacklist.txt}")
touch "$BL"

mapfile -t rows < <(vastai show instances --raw | jq -r '
  .[] | [.id, .machine_id, (.gpu_name // "?")] | @tsv')

if [ ${#rows[@]} -eq 0 ]; then
  echo "Brak wydzierżawionych instancji."
  exit 0
fi

echo "Instancje (id | machine_id | GPU):"
PS3="Wybierz numer (q = wyjście): "
select row in "${rows[@]}"; do
  if [ -z "${row:-}" ]; then
    [ "$REPLY" = "q" ] && exit 0
    continue
  fi
  IFS=$'\t' read -r id mid gpu <<<"$row"

  if grep -qx "$mid" "$BL"; then
    echo "Host $mid już jest na czarnej liście."
  else
    echo "$mid" >> "$BL"
    echo "Dodano host $mid do $BL."
  fi

  read -rp "Zniszczyć instancję $id? [t/N] " ans
  if [[ "$ans" =~ ^[tTyY]$ ]]; then
    vastai destroy instance "$id"
  fi
  break
done