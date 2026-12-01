#!/usr/bin/env bash
# Systemd distinguishes an empty machine-id from absent or uninitialized.
# Preserve the generic state's first-boot policy without copying build identities.
machine_id_kind() {
    local id=$1
    if [[ -L $id ]]; then echo symlink
    elif [[ ! -e $id ]]; then echo absent
    elif [[ ! -f $id ]]; then echo other
    elif [[ ! -s $id ]]; then echo empty
    elif cmp -s -- "$id" <(printf 'uninitialized\n'); then echo uninitialized
    else echo populated
    fi
}
seed_kind() {
    local seed=$1
    if [[ -L $seed ]]; then echo symlink
    elif [[ ! -e $seed ]]; then echo absent
    elif [[ -f $seed ]]; then echo regular
    else echo other
    fi
}
systemd_state_summary() {
    local root=$1
    printf 'machine-id=%s random-seed=%s\n' "$(machine_id_kind "$root/etc/machine-id")" "$(seed_kind "$root/var/lib/systemd/random-seed")"
}
with_generic_gaming_state() {
    local root=$1 id seed previous
    shift
    id=$root/etc/machine-id
    seed=$root/var/lib/systemd/random-seed
    previous=$(machine_id_kind "$id")
    if [[ $previous != absent && $previous != empty && $previous != uninitialized ]] ||
       [[ $(seed_kind "$seed") != absent ]]; then
        printf 'unexpected pre-existing systemd state: %s\n' "$(systemd_state_summary "$root")" >&2
        return 1
    fi
    "$@" || return
    if [[ -L $id || ( -e $id && ! -f $id ) || -L $seed || ( -e $seed && ! -f $seed ) ]]; then
        printf 'unexpected systemd state type after gaming: %s\n' "$(systemd_state_summary "$root")" >&2
        return 1
    fi
    case "$previous" in
        empty) [[ -f $id ]] && : > "$id" || return 1 ;;
        uninitialized) [[ -f $id ]] && printf 'uninitialized\n' > "$id" || return 1 ;;
        absent) rm -f -- "$id" || return ;;
    esac
    rm -f -- "$seed"
}
