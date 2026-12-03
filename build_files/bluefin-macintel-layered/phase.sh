#!/usr/bin/env bash
set -euo pipefail
export SOURCE_DATE_EPOCH="${BUILD_EPOCH:?}"
export BUILD_PHASE="$1"
export PATH="/ctx/bluefin-macintel-layered:$PATH"
source /ctx/bluefin-macintel-layered/gaming-state.sh
printf 'systemd-state before %s: %s\n' "$BUILD_PHASE" "$(systemd_state_summary /)"
if [[ $BUILD_PHASE == proton-vpn ]]; then
    if ! prepare_generic_base_id /; then
        printf 'refusing to reset unexpected or mounted initial machine state: %s\n' "$(systemd_state_summary /)" >&2
        exit 1
    fi
    printf 'systemd-state after initial normalization: %s\n' "$(systemd_state_summary /)"
fi
case "$BUILD_PHASE" in
    proton-vpn|proton-mail|proton-pass|cursor|chatgpt|openlogi)
        # Change only the four DNF temp-config paths in the pilot's copy of
        # global.sh. /tmp is private to the RUN and the transaction is serial.
        sed -E 's@^(DNF_NOSCRIPTS_CONF[A-Z_]*=).*mktemp.*$@\1/tmp/bluefin-pilot-dnf.conf@' /ctx/bluefin-macintel-layered/global-by-phase.sh > /tmp/pilot-global.sh
        test "$(grep -c '=/tmp/bluefin-pilot-dnf.conf$' /tmp/pilot-global.sh)" -eq 4
        bash /tmp/pilot-global.sh "$BUILD_PHASE"
        ;;
    gaming)
        with_generic_gaming_state / bash /ctx/shared/gaming.sh
        ;;
    common) bash /ctx/bluefin-dx/common.sh ;;
    variant)
        source /ctx/bluefin-macintel-layered/prepare-scripts.sh
        prepare_macintel_script /ctx/bluefin-dx/macintel.sh /tmp/pilot-macintel.sh
        bash /tmp/pilot-macintel.sh
        ;;
    *) exit 2 ;;
esac
db=/usr/lib/sysimage/libdnf5/transaction_history.sqlite
if [[ -e "$db-wal" || -e "$db-shm" ]]; then
    python3 /ctx/bluefin-macintel-layered/dnf-checkpoint.py "$db"
fi

# RPM uses a separate SQLite database. Empty residual WAL/SHM at a RUN
# boundary are not package content, but can churn the whole OCI layer.
rpmdb=/usr/share/rpm/rpmdb.sqlite
if [[ -e "$rpmdb-wal" || -L "$rpmdb-wal" || -e "$rpmdb-shm" || -L "$rpmdb-shm" ]]; then
    python3 /ctx/bluefin-macintel-layered/rpmdb-checkpoint.py "$rpmdb"
fi
