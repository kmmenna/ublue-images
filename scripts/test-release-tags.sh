#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export PATH="$tmp:$PATH"
export TAGS='["staging-123-1","20261201.55","20261202.1","latest","20261202.2","20261202.foo"]'
export IMAGE=ghcr.io/example/test
export LIST_FAIL=0
export LOOKUP=absent
digest="sha256:$(printf '%064d' 1)"
export DIGEST="$digest"

# Simulate existing tags plus the old GitHub REST package-version response.
cat >"$tmp/curl" <<'MOCK'
#!/usr/bin/env bash
printf '[{"name":"sha256:digest","metadata":{"container":{"tags":%s}}}]\n200\n' "$TAGS"
MOCK
cat >"$tmp/skopeo" <<'MOCK'
#!/usr/bin/env bash
set -eu
case "$1" in
  list-tags)
    [[ "${@: -1}" == "docker://$IMAGE" ]]
    if [[ "$LIST_FAIL" == 1 ]]; then exit 1; fi
    printf '{"Repository":"%s","Tags":%s}\n' "$IMAGE" "$TAGS"
    ;;
  inspect)
    [[ "${@: -1}" == "docker://$IMAGE:20261202.3" ]]
    case "$LOOKUP" in
      absent) echo 'time="now" level=fatal msg="Error retrieving manifest for image: manifest unknown"' >&2; exit 1 ;;
      denied) echo 'time="now" level=fatal msg="unauthorized: access denied"' >&2; exit 1 ;;
      same) echo "$DIGEST" ;;
      different) printf 'sha256:%064d\n' 2 ;;
      malformed) echo unknown ;;
      *) exit 99 ;;
    esac
    ;;
  manifest-digest) cat "$2" ;;
  *) exit 99 ;;
esac
MOCK
chmod +x "$tmp/curl" "$tmp/skopeo"

next() { GITHUB_TOKEN=fake bash scripts/get-next-tag-number.sh "$IMAGE" "$1" "$tmp/auth"; }
guard() { bash scripts/check-release-tag.sh "$IMAGE" 20261202.3 "$digest" "$tmp/auth"; }
expect() {
  local want=$1 out
  shift
  out=$("$@") || { echo "FAIL: command failed, expected $want: $*" >&2; exit 1; }
  [[ "$out" == "$want" ]] || { echo "FAIL: expected $want, got $out: $*" >&2; exit 1; }
}
reject() {
  local out
  if out=$("$@" 2>"$tmp/error"); then
    echo "FAIL: unexpectedly succeeded: $*" >&2; exit 1
  fi
  [[ -z "$out" ]] || { echo "FAIL: emitted output on failure: $out" >&2; exit 1; }
}

expect 3 next 20261202
TAGS='["20261202.10","20261202.9","20261202.2"]' expect 11 next 20261202
expect 1 next 20261203
TAGS='[]' expect 1 next 20261202
LIST_FAIL=1 reject next 20261202
TAGS=null reject next 20261202
TAGS='[17]' reject next 20261202
reject next not-a-date
expect absent guard
LOOKUP=same expect same guard
LOOKUP=different reject guard
grep -q 'refusing to overwrite' "$tmp/error"
LOOKUP=denied reject guard
LOOKUP=malformed reject guard
echo 'Release tag tests passed'
