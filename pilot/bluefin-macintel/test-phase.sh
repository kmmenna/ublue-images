#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
source pilot/bluefin-macintel/prepare-scripts.sh
prepare_macintel_script build_files/bluefin-dx/macintel.sh "$root/macintel.sh"
bash -n "$root/macintel.sh"
grep -Fxq 'DNF_NOSCRIPTS_CONF=/tmp/bluefin-macintel-dnf.conf' "$root/macintel.sh"
grep -Fxq 'AKMODS_OUT=/tmp/bluefin-macintel-akmods' "$root/macintel.sh"
grep -Fxq 'mkdir -m 0700 -- "${AKMODS_OUT}"' "$root/macintel.sh"
grep -Fxq 'dnf5 install -y "${AKMODS_OUT}"/*.rpm' "$root/macintel.sh"
grep -Fq 'runuser -u akmods -- akmodsbuild' "$root/macintel.sh"
( set +e; prepare_macintel_script /dev/null "$root/unknown.sh"; [[ $? -ne 0 ]] )
mapfile -t phases < <(sed -n 's/.*__pilot\/phase\.sh \([a-z-]*\)$/\1/p' Containerfile.bluefin-macintel-pilot)
[[ ${phases[*]} == 'proton-vpn proton-mail proton-pass cursor chatgpt openlogi gaming common variant' ]]
