#!/usr/bin/env bash
# Usage: get-next-tag-number.sh <registry/owner/image> <YYYYMMDD> <authfile>
# Prints the next number for this image and UTC date.
set -euo pipefail
image="${1:?Missing registry/owner/image}"
date_prefix="${2:?Missing date prefix}"
authfile="${3:?Missing authfile}"
[[ "$date_prefix" =~ ^[0-9]{8}$ ]] || { echo "Invalid date prefix: $date_prefix" >&2; exit 1; }

# Skopeo follows registry pagination. Treat an unavailable list as an error,
# not as an empty image history.
response=$(skopeo list-tags --retry-times 3 --authfile "$authfile" "docker://$image")
tags=$(jq -er --arg image "$image" '
  if .Repository == $image and (.Tags | type == "array" and all(.[]; type == "string"))
  then .Tags | join("\n")
  else error("Unexpected registry tag list")
  end
' <<< "$response")
max=0
while IFS= read -r tag; do
  if [[ "$tag" =~ ^${date_prefix}\.([1-9][0-9]*)$ ]]; then
    number="${BASH_REMATCH[1]}"
    # Leave headroom for incrementing without signed integer overflow.
    (( ${#number} <= 18 )) || { echo "Release sequence is too large: $tag" >&2; exit 1; }
    if (( number > max )); then max=$number; fi
  fi
done <<< "$tags"
printf '%s\n' "$((max + 1))"
