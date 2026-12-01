#!/usr/bin/env bash
prepare_macintel_script() {
    local original=$1 dest=$2
    # The context is unchanged. The copy lives in this RUN's private /tmp.
    [[ $(grep -Fxc 'DNF_NOSCRIPTS_CONF=$(mktemp)' "$original") == 1 ]] || return 1
    [[ $(grep -Fxc 'AKMODS_OUT=$(mktemp -d)' "$original") == 1 ]] || return 1
    [[ $(grep -Fc 'runuser -u akmods -- akmodsbuild -o ' "$original") == 1 ]] || return 1
    sed -e 's@^DNF_NOSCRIPTS_CONF=.*$@DNF_NOSCRIPTS_CONF=/tmp/bluefin-macintel-dnf.conf@' \
        -e '/^AKMODS_OUT=/c\AKMODS_OUT=/tmp/bluefin-macintel-akmods\nmkdir -m 0700 -- "${AKMODS_OUT}"' \
        -e '/^runuser -u akmods -- akmodsbuild -o /c\python3 /ctx/bluefin-macintel-layered/prepare-akmodsbuild.py "$(command -v akmodsbuild)" /tmp/bluefin-pilot-akmodsbuild\nrunuser -u akmods -- env "SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH:?}" bash /tmp/bluefin-pilot-akmodsbuild -o "${AKMODS_OUT}" -k "${KERNEL_RELEASE}" "${WL_SRC_RPM}"' \
        "$original" > "$dest"
}
