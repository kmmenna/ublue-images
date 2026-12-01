#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/../pilot/bluefin-macintel/gaming-state.sh"
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
mkdir -p "$root/etc" "$root/var/lib/systemd"
simulate() {
    printf 'transient-build-id' > "$root/etc/machine-id"
    printf 'transient-seed' > "$root/var/lib/systemd/random-seed"
}
: > "$root/etc/machine-id"
with_generic_gaming_state "$root" simulate
[[ -f "$root/etc/machine-id" && ! -s "$root/etc/machine-id" ]]
[[ ! -e "$root/var/lib/systemd/random-seed" ]]
rm "$root/etc/machine-id"
with_generic_gaming_state "$root" simulate
[[ ! -e "$root/etc/machine-id" && ! -e "$root/var/lib/systemd/random-seed" ]]
printf 'preexisting' > "$root/var/lib/systemd/random-seed"
if with_generic_gaming_state "$root" simulate; then exit 1; fi
[[ $(cat "$root/var/lib/systemd/random-seed") == preexisting ]]
rm "$root/var/lib/systemd/random-seed"
printf 'preexisting' > "$root/etc/machine-id"
if with_generic_gaming_state "$root" simulate; then exit 1; fi
[[ $(cat "$root/etc/machine-id") == preexisting ]]
# Systemd's sentinel triggers first-boot behavior and must not become empty.
printf 'uninitialized\n' > "$root/etc/machine-id"
[[ $(systemd_state_summary "$root") == 'machine-id=uninitialized random-seed=absent' ]]
with_generic_gaming_state "$root" simulate
cmp -s -- "$root/etc/machine-id" <(printf 'uninitialized\n')
[[ ! -e "$root/var/lib/systemd/random-seed" ]]
# No diagnostics should expose the ID or seed content.
printf 'private-value' > "$root/etc/machine-id"
printf 'private-seed' > "$root/var/lib/systemd/random-seed"
[[ $(systemd_state_summary "$root") == 'machine-id=populated random-seed=regular' ]]
