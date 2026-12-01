#!/usr/bin/env bash
set -euo pipefail
export SOURCE_DATE_EPOCH="${PILOT_EPOCH:?}"
export PILOT_PHASE="$1"
export PATH="/ctx/__pilot:$PATH"
case "$PILOT_PHASE" in
    proton-vpn|proton-mail|proton-pass|cursor|chatgpt|openlogi)
        # Change only the four DNF temp-config paths in the pilot's copy of
        # global.sh. /tmp is private to the RUN and the transaction is serial.
        sed -E 's@^(DNF_NOSCRIPTS_CONF[A-Z_]*=).*mktemp.*$@\1/tmp/aurora-pilot-dnf.conf@' /ctx/global.sh > /tmp/pilot-global.sh
        test "$(grep -c '=\/tmp\/aurora-pilot-dnf.conf$' /tmp/pilot-global.sh)" -eq 4
        bash /tmp/pilot-global.sh "$PILOT_PHASE"
        ;;
    gaming)
        source /ctx/__pilot/gaming-state.sh
        with_generic_gaming_state / bash /ctx/shared/gaming.sh
        ;;
    variant) bash /ctx/aurora-dx/common.sh && bash /ctx/aurora-dx/nvidia.sh ;;
    package-control)
        # Real installed-package change, not a marker. Keep attempted install
        # inputs identical to the repeat, and do not bypass RPM dependencies.
        rpm -e --noscripts proton-vpn-gnome-desktop
        exit 0
        ;;
    *) exit 2 ;;
esac
db=/usr/lib/sysimage/libdnf5/transaction_history.sqlite
if [[ -e "$db-wal" || -e "$db-shm" ]]; then
    python3 /ctx/__pilot/proton_checkpoint.py "$db"
fi
