#!/usr/bin/env bash
prepare_macintel_script() {
    local original=$1 dest=$2
    # The context is unchanged. The copy lives in this RUN's private /tmp.
    [[ $(grep -Fxc 'DNF_NOSCRIPTS_CONF=$(mktemp)' "$original") == 1 ]] || return 1
    [[ $(grep -Fxc 'AKMODS_OUT=$(mktemp -d)' "$original") == 1 ]] || return 1
    sed -e 's@^DNF_NOSCRIPTS_CONF=.*$@DNF_NOSCRIPTS_CONF=/tmp/bluefin-macintel-dnf.conf@' \
        -e '/^AKMODS_OUT=/c\AKMODS_OUT=/tmp/bluefin-macintel-akmods\nmkdir -m 0700 -- "${AKMODS_OUT}"' \
        "$original" > "$dest"
}
