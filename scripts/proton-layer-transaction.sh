#!/usr/bin/env bash
set -euo pipefail

snapshot=/snapshot
repo=/etc/yum.repos.d/protonvpn-fedora-stable.repo
mkdir -p /etc/yum.repos.d
if [[ $1 == capture ]]; then
    cat > "$snapshot/proton.repo" <<'REPO'
[protonvpn-fedora-stable]
name=Proton VPN Fedora Stable
baseurl=https://repo.protonvpn.com/fedora-$releasever-stable
enabled=1
gpgcheck=1
repo_gpgcheck=1
gpgkey=https://repo.protonvpn.com/fedora-$releasever-stable/public_key.asc
skip_if_unavailable=0
REPO
    install -m 0644 "$snapshot/proton.repo" "$repo"
    wget -q "https://repo.protonvpn.com/fedora-$(rpm -E '%fedora')-stable/public_key.asc" \
        -O "$snapshot/proton.asc"
    cache=/tmp/proton-replay-cache
    # Perform the real signed transaction in this disposable container before
    # collecting its exact cached RPMs. It is never committed.
    dnf5 -y --setopt=tsflags=noscripts --setopt=keepcache=1 --setopt="cachedir=$cache" \
        --setopt='*.countme=0' install proton-vpn-gnome-desktop
    mkdir -p "$snapshot/rpms"
    while IFS= read -r -d '' rpmfile; do
        name=${rpmfile##*/}
        test ! -e "$snapshot/rpms/$name"
        install -m 0644 "$rpmfile" "$snapshot/rpms/$name"
    done < <(find "$cache" -type f -name '*.rpm' -print0 | sort -z)
    ls "$snapshot"/rpms/proton-vpn-gnome-desktop-*.rpm >/dev/null
    cd "$snapshot"
    LC_ALL=C sha256sum proton.repo proton.asc rpms/*.rpm > SHA256SUMS
    rpm -qa --qf '%{NAME} %{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | LC_ALL=C sort > expected-rpm.txt
    exit 0
fi

case "$1" in
    clock) unset SOURCE_DATE_EPOCH; conf=$(mktemp) ;;
    fixed|checkpoint|checkpoint-control|package-control) export SOURCE_DATE_EPOCH="$2"; conf=/tmp/proton-pilot-dnf.conf ;;
    *) echo "Unexpected Proton experiment mode: $1" >&2; exit 2 ;;
esac

(cd "$snapshot" && sha256sum -c SHA256SUMS --quiet)
install -m 0644 "$snapshot/proton.repo" "$repo"
rpmkeys --import "$snapshot/proton.asc"
printf '[main]\ntsflags=noscripts\n' > "$conf"
# With all online repositories disabled, countme cannot contact the network or
# update its state. No production .repo file is modified to disable it.
dnf5 -c "$conf" -y --disable-repo='*' --setopt=localpkg_gpgcheck=1 \
    install "$snapshot"/rpms/*.rpm
rm -f "$conf"
rpm -q proton-vpn-gnome-desktop
mapfile -t units < <(rpm -ql proton-vpn-daemon | grep '\.service$')
(("${#units[@]}" > 0))
for unit in "${units[@]}"; do systemctl enable "${unit##*/}"; done

if [[ $1 == package-control || $1 == checkpoint-control ]]; then
    # An actual installed-package change, not a marker or modified archive.
    rpm -e --noscripts proton-vpn-gnome-desktop
fi

if [[ $1 == checkpoint || $1 == checkpoint-control ]]; then
    python3 /pilot/proton_checkpoint.py /usr/lib/sysimage/libdnf5/transaction_history.sqlite
fi
