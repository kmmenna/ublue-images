#!/usr/bin/env bash
# Usage: check-release-tag.sh <registry/owner/image> <dated-tag> <new-digest> <authfile>
# Prints "absent" or "same". Any collision or uncertain lookup fails closed.
set -euo pipefail
image="${1:?Missing registry/owner/image}"
tag="${2:?Missing tag}"
digest="${3:?Missing digest}"
authfile="${4:?Missing authfile}"
[[ "$tag" =~ ^[0-9]{8}\.[1-9][0-9]*$ && "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || exit 1

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
if skopeo inspect --retry-times 3 --authfile "$authfile" --raw "docker://$image:$tag" >"$tmp/manifest" 2>"$tmp/error"; then
  current=$(skopeo manifest-digest "$tmp/manifest")
  if [[ "$current" != "$digest" ]]; then
    printf 'Dated tag %s:%s resolved to %s, refusing to overwrite with %s\n' "$image" "$tag" "$current" "$digest" >&2
    exit 1
  fi
  printf 'same\n'
else
  # The Distribution API's MANIFEST_UNKNOWN is the only allowed lookup failure.
  # Fail closed on authorization, missing repositories and transient errors.
  if grep -Eq 'level=fatal msg="(Error retrieving manifest for image: |Error parsing image name .*: )manifest unknown(: [^"]+)?"$' "$tmp/error"; then
    printf 'absent\n'
  else
    cat "$tmp/error" >&2
    echo "Could not verify whether $image:$tag is available" >&2
    exit 1
  fi
fi
