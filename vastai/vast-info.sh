#!/usr/bin/env bash
# użycie: ./info.sh [id]  — parametry instancji do podpięcia w WebUI

ROOT=${ROOT:-$(dirname "$(realpath "${BASH_SOURCE[0]}")")}
QUIET=1
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/instance.sh"

if curl -sf --max-time 3 "http://127.0.0.1:$PORT/v1/models" >/dev/null; then
	STATUS="odpowiada"
else
	STATUS="nie odpowiada (tunel nie działa? ./ssh_tunel.sh up $INST)"
fi

cat <<EOF
Instancja:        $INST
Model:            $HF_MODEL
URL API (host):   http://127.0.0.1:$PORT/v1
URL API (Docker): http://host.docker.internal:$PORT/v1
Klucz API:        dowolny tekst (serwer bez --api-key)
Połączenie:       $STATUS
EOF