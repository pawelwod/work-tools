#!/usr/bin/env bash
set -euo pipefail

LIKE_LIST=$(realpath -m "${VAST_LIKE_LIST:-like-list.txt}")
touch "$LIKE_LIST"

mapfile -t rows < <(vastai show instances --raw | jq -r '
  .[] | select(.machine_id != null) | [.id, .machine_id, (.gpu_name // "?")] | @tsv')

if [ "${#rows[@]}" -eq 0 ]; then
  echo "Brak wydzierżawionych instancji."
  exit 0
fi

echo "Instancje (id | machine_id | GPU):"
PS3="Wybierz host do polubienia (q = wyjście): "
select row in "${rows[@]}"; do
  if [ -z "${row:-}" ]; then
    [ "$REPLY" = "q" ] && exit 0
    continue
  fi

  IFS=$'\t' read -r _ machine_id _ <<<"$row"
  if grep -Fqx "$machine_id" "$LIKE_LIST"; then
    echo "Host $machine_id jest już na liście $LIKE_LIST."
  else
    echo "$machine_id" >> "$LIKE_LIST"
    echo "Dodano host $machine_id do $LIKE_LIST."
  fi
  break
done