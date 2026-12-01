#!/usr/bin/env bash
set -euo pipefail

: "${PILOT_REPORT:?}" "${PILOT_EPOCH:?}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$PILOT_REPORT" "$tmp/snapshot"
snapshot=$tmp/snapshot
base=$(bash scripts/list-images.sh | awk '$1 == "aurora-dx" && $2 == "nvidia" {print $3}')
[[ $base == ghcr.io/ublue-os/*:* ]]
digest=$(skopeo inspect --retry-times 3 --no-tags --format '{{.Digest}}' "docker://$base")
[[ $digest =~ ^sha256:[0-9a-f]{64}$ ]]
base="${base%:*}@$digest"
printf '%s\n' "$base" | tee "$PILOT_REPORT/base.txt"
podman pull "$base"
podman image inspect --format '{{json .RootFS.Layers}}' "$base" > "$tmp/base-diffids.json"
podman run --pull=never --rm --user 0 --entrypoint /bin/bash \
    -v "$PWD/scripts:/pilot:ro" -v "$snapshot:/snapshot:rw" "$base" /pilot/proton-layer-transaction.sh capture
cp "$snapshot"/{SHA256SUMS,expected-rpm.txt} "$PILOT_REPORT/"

for case in fixed-a fixed-b checkpoint-a checkpoint-b checkpoint-control; do
    case_dir=$PILOT_REPORT/$case
    mkdir -p "$case_dir"
    mode=${case%-[ab]}
    timestamp=()
    [[ $mode == clock ]] || timestamp=(--timestamp "$PILOT_EPOCH")
    image=localhost/aurora-proton-pilot:$case
    buildah build --layers --no-cache --pull=never --network=none \
        "${timestamp[@]}" --build-arg "BASE_IMAGE=$base" --build-arg "PILOT_CASE=$mode" \
        --build-arg "PILOT_EPOCH=$PILOT_EPOCH" --volume "$PWD/scripts:/pilot:ro" \
        --volume "$snapshot:/snapshot:ro" -f Containerfile.proton-pilot -t "$image" .
    podman image inspect --format '{{json .RootFS.Layers}}' "$image" > "$case_dir/diffids.json"
    jq -er --slurpfile base "$tmp/base-diffids.json" '
        . as $candidate | $base[0] as $prefix |
        if ($candidate | length) == (($prefix | length) + 1)
            and $candidate[:-1] == $prefix
        then $candidate[-1] else error("expected identical base and exactly one custom layer") end
    ' "$case_dir/diffids.json" | tee "$case_dir/diffid.txt"
    podman run --pull=never --rm --read-only --network=none --entrypoint /usr/bin/rpm "$image" \
        -qa --qf '%{NAME} %{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' |
        LC_ALL=C sort > "$case_dir/rpm.txt"
    if [[ $case == checkpoint-control ]]; then
        grep -v '^proton-vpn-gnome-desktop ' "$PILOT_REPORT/expected-rpm.txt" > "$tmp/expected-control.txt"
        diff -u "$tmp/expected-control.txt" "$case_dir/rpm.txt"
    else
        diff -u "$PILOT_REPORT/expected-rpm.txt" "$case_dir/rpm.txt"
    fi
    podman push --format oci --compress --compression-format zstd --compression-level 3 \
        "$image" "dir:$tmp/oci"
    jq -cer '.layers[-1] |
        select(.mediaType == "application/vnd.oci.image.layer.v1.tar+zstd") |
        select(.digest | test("^sha256:[0-9a-f]{64}$"))' \
        "$tmp/oci/manifest.json" > "$case_dir/custom-layer.json"
    blob=$(jq -er .digest "$case_dir/custom-layer.json")
    zstd -dc "$tmp/oci/${blob#sha256:}" | python3 scripts/proton_layer_pilot.py inventory > "$case_dir/paths.json"
    rm -rf "$tmp/oci"
    podman rmi "$image"
done

python3 scripts/proton_layer_pilot.py summarize "$PILOT_REPORT" | tee -a "$GITHUB_STEP_SUMMARY"
