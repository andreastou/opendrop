#!/bin/bash
# Runs as root via pkexec/sudo. Starts OWL and stops it when stdin closes.
set -u
RUNDIR="$1"
IFACE="$2"
CHANNEL="$3"

case "$RUNDIR" in
    /tmp/opendrop-owl.*) ;;
    *) echo "owl-root.sh: unexpected run directory" >&2; exit 1 ;;
esac

had_nm=0
if command -v nmcli >/dev/null && nmcli -t -f DEVICE device 2>/dev/null | grep -qx "$IFACE"; then
    had_nm=1
    nmcli device set "$IFACE" managed no || true
fi

# Ctrl+C in the launcher's terminal reaches us too: ignore it here (OWL inherits
# that) and shut down cleanly once the launcher has exited.
trap '' INT

LD_LIBRARY_PATH="$RUNDIR/lib" "$RUNDIR/owl" -i "$IFACE" -c "$CHANNEL" </dev/null &
OWL_PID=$!

# Block until the launcher exits (it holds our stdin open), or OWL dies.
while kill -0 "$OWL_PID" 2>/dev/null; do
    read -r -t 1 _
    rc=$?
    [[ $rc -eq 0 ]] && continue
    # read returns >128 on timeout; anything else (EOF) means the launcher is gone
    [[ $rc -gt 128 ]] || break
done

kill "$OWL_PID" 2>/dev/null
wait "$OWL_PID" 2>/dev/null
if [[ $had_nm -eq 1 ]]; then
    nmcli device set "$IFACE" managed yes || true
fi
rm -rf "$RUNDIR"
