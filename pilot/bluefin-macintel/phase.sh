#!/usr/bin/env bash
set -euo pipefail
export SOURCE_DATE_EPOCH="${PILOT_EPOCH:?}"
export PILOT_PHASE="$1"
export PATH="/ctx/__pilot:$PATH"
source /ctx/__pilot/gaming-state.sh
printf 'systemd-state before %s: %s\n' "$PILOT_PHASE" "$(systemd_state_summary /)"
if [[ $PILOT_PHASE == proton-vpn ]]; then
    if ! prepare_generic_base_id /; then
        printf 'refusing to reset unexpected or mounted initial machine state: %s\n' "$(systemd_state_summary /)" >&2
        exit 1
    fi
    printf 'systemd-state after initial normalization: %s\n' "$(systemd_state_summary /)"
fi
case "$PILOT_PHASE" in
    proton-vpn|proton-mail|proton-pass|cursor|chatgpt|openlogi)
        # Change only the four DNF temp-config paths in the pilot's copy of
        # global.sh. /tmp is private to the RUN and the transaction is serial.
        sed -E 's@^(DNF_NOSCRIPTS_CONF[A-Z_]*=).*mktemp.*$@\1/tmp/bluefin-pilot-dnf.conf@' /ctx/__pilot/global-by-phase.sh > /tmp/pilot-global.sh
        test "$(grep -c '=\/tmp\/bluefin-pilot-dnf.conf$' /tmp/pilot-global.sh)" -eq 4
        bash /tmp/pilot-global.sh "$PILOT_PHASE"
        ;;
    gaming)
        with_generic_gaming_state / bash /ctx/shared/gaming.sh
        ;;
    common) bash /ctx/bluefin-dx/common.sh ;;
    variant)
        source /ctx/__pilot/prepare-scripts.sh
        prepare_macintel_script /ctx/bluefin-dx/macintel.sh /tmp/pilot-macintel.sh
        bash /tmp/pilot-macintel.sh
        ;;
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
