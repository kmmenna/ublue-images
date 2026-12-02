#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
source build_files/bluefin-macintel-layered/prepare-scripts.sh
prepare_macintel_script build_files/bluefin-dx/macintel.sh "$root/macintel.sh"
bash -n "$root/macintel.sh"
grep -Fxq 'DNF_NOSCRIPTS_CONF=/tmp/bluefin-macintel-dnf.conf' "$root/macintel.sh"
grep -Fxq 'AKMODS_OUT=/tmp/bluefin-macintel-akmods' "$root/macintel.sh"
grep -Fxq 'mkdir -m 0700 -- "${AKMODS_OUT}"' "$root/macintel.sh"
grep -Fxq 'dnf5 install -y "${AKMODS_OUT}"/*.rpm' "$root/macintel.sh"
grep -Fq 'prepare-akmodsbuild.py "$(command -v akmodsbuild)"' "$root/macintel.sh"
grep -Fq 'runuser -u akmods -- env "SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH:?}" bash /tmp/bluefin-pilot-akmodsbuild' "$root/macintel.sh"
cat > "$root/akmodsbuild" <<'AKMODS'
#!/bin/bash
if ! tmpdir="$(mktemp -d -p /tmp "${myprog}.XXXXXXXX")" ; then
    exit 1
fi
/usr/bin/time --format='%x' --output="${tmpdir}/.jobexit" rpmbuild \
    --define "_topdir ${tmpdir}/" \
    --rebuild "${source_rpm}"
AKMODS
python3 build_files/bluefin-macintel-layered/prepare-akmodsbuild.py "$root/akmodsbuild" "$root/patched"
bash -n "$root/patched"
grep -Fq 'mkdir -m 0700 -- /tmp/bluefin-pilot-wl-build' "$root/patched"
grep -Fq -- '--define "_buildhost bluefin-pilot"' "$root/patched"
grep -Fq -- '--define "use_source_date_epoch_as_buildtime 1"' "$root/patched"
grep -Fq -- '--rebuild "${source_rpm}"' "$root/patched"
if python3 build_files/bluefin-macintel-layered/prepare-akmodsbuild.py /dev/null "$root/incompatible" 2>/dev/null; then
    echo 'Unsupported akmodsbuild script unexpectedly accepted' >&2
    exit 1
fi
( set +e; prepare_macintel_script /dev/null "$root/unknown.sh"; [[ $? -ne 0 ]] )
mapfile -t phases < <(sed -n 's/.*bluefin-macintel-layered\/phase\.sh \([a-z-]*\)$/\1/p' Containerfile.bluefin-macintel)
[[ ${phases[*]} == 'proton-vpn proton-mail proton-pass cursor chatgpt openlogi gaming common variant' ]]

# Ensure the split copy neither adds, removes, nor changes any production
# command. The only differences should be function wrappers and dispatch.
global=build_files/bluefin-macintel-layered/global-by-phase.sh
bash -n "$global"
sed '/^case "${1:-all}" in$/,$d; /^install_[a-z_]*() {$/d; /^}$/d; /^[[:space:]]*$/d' "$global" > "$root/wrapped-commands"
sed '/^[[:space:]]*$/d' build_files/global.sh > "$root/production-commands"
diff -u "$root/production-commands" "$root/wrapped-commands"
# Exercise the actual dispatcher, but swap the function bodies for markers
# so testing selection never runs package installation.
sed -n '/^case "${1:-all}" in$/,$p' "$global" > "$root/dispatch"
for phase in proton-vpn proton-mail proton-pass cursor chatgpt openlogi; do
    actual=$(bash -c '
        for name in proton_vpn proton_mail proton_pass cursor chatgpt openlogi; do
            eval "install_$name() { printf '\''%s\\n'\'' $name; }"
        done
        source "$1" "$2"
    ' -- "$root/dispatch" "$phase")
    [[ $actual == "${phase//-/_}" ]]
done
