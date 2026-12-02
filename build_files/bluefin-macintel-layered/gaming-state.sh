#!/usr/bin/env bash
# Systemd distinguishes an empty machine-id from absent or uninitialized.
# Preserve the generic state's first-boot policy without copying build identities.
machine_id_kind() {
    local id=$1 line size
    if [[ -L $id ]]; then echo symlink
    elif [[ ! -e $id ]]; then echo absent
    elif [[ ! -f $id ]]; then echo other
    elif [[ ! -s $id ]]; then echo empty
    elif cmp -s -- "$id" <(printf 'uninitialized\n'); then echo uninitialized
    else
        IFS= read -r line < "$id" || true
        size=$(stat -c %s -- "$id")
        if [[ $line =~ ^[[:xdigit:]]{32}$ && ( $size == 32 || $size == 33 ) ]]; then
            echo hex-id
        elif ! LC_ALL=C grep -aq '[^[:space:]]' "$id"; then
            echo blank
        else
            echo populated
        fi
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
prepare_generic_base_id() {
    local root=$1 id kind
    id=$root/etc/machine-id
    kind=$(machine_id_kind "$id")
    [[ $(seed_kind "$root/var/lib/systemd/random-seed") == absent ]] || return 1
    case "$kind" in
        empty|absent|uninitialized) ;;
        blank|hex-id)
            # Never write to a standalone mount, which may belong to the runner.
            command -v findmnt >/dev/null || return 1
            if findmnt -n -M "$id" >/dev/null; then return 1; fi
            : > "$id"
            ;;
        *) return 1 ;;
    esac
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
