#!/usr/bin/env bash
# Preserve the generic image's empty-or-absent machine-id and absent seed.
# Never restore a fixed build ID/seed or erase pre-existing machine state.
with_generic_gaming_state() {
    local root=$1 id seed keep_empty=0
    shift
    id=$root/etc/machine-id
    seed=$root/var/lib/systemd/random-seed
    if [[ -L $id || ( -e $id && ( ! -f $id || -s $id ) ) || -e $seed || -L $seed ]]; then
        echo "unexpected pre-existing systemd machine state before gaming phase" >&2
        return 1
    fi
    [[ ! -f $id ]] || keep_empty=1
    "$@" || return
    if [[ -L $id || ( -e $id && ! -f $id ) || -L $seed || ( -e $seed && ! -f $seed ) ]]; then
        echo "unexpected systemd machine state type after gaming phase" >&2
        return 1
    fi
    if (( keep_empty )); then
        [[ -f $id ]] || return 1
        : > "$id"
    else
        rm -f -- "$id" || return
    fi
    rm -f -- "$seed"
}
