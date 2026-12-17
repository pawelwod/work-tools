
#!/usr/bin/env bash
set -xEeuo pipefail

# --------------------------------------------------
# Configuration
# --------------------------------------------------

PORT=6010
XDISPLAY=:0
AUTH="/run/user/1000/gdm/Xauthority"
XSOCKET="/tmp/.X11-unix/X0"

VM_HOST="${1:?Usage: $0 VM_HOST VM_USER}"
VM_USER="${2:?Usage: $0 VM_HOST VM_USER}"

RUNDIR="/run/user/$(id -u)"
PIDFILE="$RUNDIR/x11-vm-proxy.pid"
IPFILE="$RUNDIR/x11-vm-proxy.ip"
LOGFILE="$RUNDIR/x11-vm-proxy.log"

# --------------------------------------------------
# Resolve VM IP
# --------------------------------------------------

VM_IP=$(
    getent ahostsv4 "$VM_HOST" |
    awk 'NR==1 {print $1}'
)

if [[ -z "$VM_IP" ]]; then
    echo "Cannot resolve VM hostname: $VM_HOST" >&2
    exit 1
fi

# Determine host IP used to reach VM
HOST_IP=$(
    ip -4 route get "$VM_IP" |
    awk '{for(i=1;i<=NF;i++) if($i=="src") {print $(i+1); exit}}'
)

if [[ -z "$HOST_IP" ]]; then
    echo "Cannot determine host IP for $VM_IP" >&2
    exit 1
fi

# --------------------------------------------------
# Validate X11
# --------------------------------------------------

DISPLAY_NUM="${XDISPLAY##*:}"

if [[ ! "$DISPLAY_NUM" =~ ^[0-9]+$ ]]; then
    echo "Invalid display: $XDISPLAY" >&2
    exit 1
fi

if [[ ! -S "$XSOCKET" ]]; then
    echo "X11 socket not found: $XSOCKET" >&2
    exit 1
fi

if [[ ! -r "$AUTH" ]]; then
    echo "Xauthority file not readable: $AUTH" >&2
    exit 1
fi

# --------------------------------------------------
# Find X11 cookie
# --------------------------------------------------

COOKIE_HEX=$(
    xauth -f "$AUTH" list |
    awk '$2 == "MIT-MAGIC-COOKIE-1" {
        print $3
        exit
    }'
)

if [[ -z "$COOKIE_HEX" ]]; then
    echo "Cannot find MIT-MAGIC-COOKIE-1 in $AUTH" >&2
    exit 1
fi

# --------------------------------------------------
# Create temporary Xauthority file
# --------------------------------------------------

AUTH_TMP=$(mktemp)
ENV_TMP=$(mktemp)
chmod 600 "$AUTH_TMP" "$ENV_TMP"

cleanup() {
    rm -f "$AUTH_TMP" "$ENV_TMP"
}
trap cleanup EXIT

# Display :10 on VM connects to TCP port 6010.
# The X server itself remains display :0.
xauth -f "$AUTH_TMP" add "${HOST_IP}:${PORT#600}" \
    MIT-MAGIC-COOKIE-1 "$COOKIE_HEX"

# Create environment file for the VM
cat > "$ENV_TMP" <<EOF
export DISPLAY="${HOST_IP}:$((PORT - 6000))"
export XAUTHORITY="\$HOME/.Xauthority"
export GDK_BACKEND=x11
EOF

# --------------------------------------------------
# Stop old proxy if it exists
# --------------------------------------------------

if [[ -f "$PIDFILE" ]]; then
    OLD_PID=$(cat "$PIDFILE")

    if kill -0 "$OLD_PID" 2>/dev/null; then
        kill "$OLD_PID"
        for _ in {1..20}; do
            kill -0 "$OLD_PID" 2>/dev/null || break
            sleep 0.1
        done
    fi

    rm -f "$PIDFILE"
fi

# --------------------------------------------------
# Start socat proxy
# --------------------------------------------------

socat \
    "TCP4-LISTEN:$PORT,bind=$HOST_IP,reuseaddr,fork,range=$VM_IP:255.255.255.255" \
    "UNIX-CONNECT:$XSOCKET" \
    >>"$LOGFILE" 2>&1 &

PROXY_PID=$!
echo "$PROXY_PID" > "$PIDFILE"
echo "$VM_IP" > "$IPFILE"

sleep 0.3

if ! kill -0 "$PROXY_PID" 2>/dev/null; then
    echo "Failed to start socat. Log: $LOGFILE" >&2
    cat "$LOGFILE" >&2
    exit 1
fi

# --------------------------------------------------
# Transfer Xauthority using SSH hostname
# --------------------------------------------------

scp -q \
    -o PermitLocalCommand=no \
    -o ControlMaster=no \
    -o ControlPath=none \
    "$AUTH_TMP" \
    "$VM_USER@$VM_HOST:.Xauthority"

scp -q \
    -o PermitLocalCommand=no \
    -o ControlMaster=no \
    -o ControlPath=none \
    "$ENV_TMP" \
    "$VM_USER@$VM_HOST:.bash_aliases"

# --------------------------------------------------
# Summary
# --------------------------------------------------

echo "X11 proxy started"
echo "  VM hostname : $VM_HOST"
echo "  VM IP       : $VM_IP"
echo "  Host IP     : $HOST_IP"
echo "  Display VM  : $HOST_IP:$((PORT - 6000))"
echo "  TCP port    : $PORT"
echo "  Proxy PID   : $PROXY_PID" 

