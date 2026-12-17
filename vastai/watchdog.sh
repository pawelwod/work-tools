#!/bin/bash
# watchdog: niszczy instancję, gdy przez $1 minut nie ma połączenia SSH (tunelu)
: "${CONTAINER_ID:?brak CONTAINER_ID}" "${CONTAINER_API_KEY:?brak CONTAINER_API_KEY}"
LIMIT=$(( ${1:?minuty} * 60 ))

# sshd sam zamyka martwe połączenia (np. po awarii hosta)
sed -i '/^ClientAlive/d' /etc/ssh/sshd_config
printf 'ClientAliveInterval 15\nClientAliveCountMax 3\n' >> /etc/ssh/sshd_config
for p in /proc/[0-9]*; do
  [ -r "$p/cmdline" ] || continue
  case "$(tr '\0' ' ' < "$p/cmdline")" in */sbin/sshd*) kill -HUP "${p#/proc/}"; break;; esac
done

LAST=$(date +%s)
while sleep 30; do
  if awk '$4=="01" && $2 ~ /:0016$/ {f=1} END {exit !f}' /proc/net/tcp*; then
    LAST=$(date +%s)
  elif [ $(( $(date +%s) - LAST )) -ge "$LIMIT" ]; then
    echo "$(date) brak tunelu przez $1 min, niszczę $CONTAINER_ID"
    curl -sS -X DELETE "https://console.vast.ai/api/v0/instances/$CONTAINER_ID" -H "Authorization: Bearer $CONTAINER_API_KEY"; echo
  fi
done
