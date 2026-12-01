#!/bin/bash

set -ouex pipefail

### Install packages (global - applied to all images)

install_proton_vpn() {
### Install Proton AG official packages

# Proton VPN - Let DNF resolve packages from the official stable repository.
# Keep signature checks for both the repository metadata and its RPMs.
install -d /etc/yum.repos.d
cat > /etc/yum.repos.d/protonvpn-fedora-stable.repo <<'EOF'
[protonvpn-fedora-stable]
name=Proton VPN Fedora Stable
baseurl=https://repo.protonvpn.com/fedora-$releasever-stable
enabled=1
gpgcheck=1
repo_gpgcheck=1
gpgkey=https://repo.protonvpn.com/fedora-$releasever-stable/public_key.asc
skip_if_unavailable=0
EOF

# Install with tsflags=noscripts: the daemon's %posttrans tries to run systemctl (no systemd in container build).
DNF_NOSCRIPTS_CONF=$(mktemp)
printf '[main]\ntsflags=noscripts\n' > "${DNF_NOSCRIPTS_CONF}"
dnf5 -c "${DNF_NOSCRIPTS_CONF}" install -y proton-vpn-gnome-desktop
rm -f "${DNF_NOSCRIPTS_CONF}"
# Enable daemon unit(s) from proton-vpn-daemon (exact unit name varies by package version)
for unit in $(rpm -ql proton-vpn-daemon 2>/dev/null | grep '\.service$'); do
  systemctl enable "$(basename "$unit")"
done
}

install_proton_mail() {
# Proton Mail Desktop App - Download and install RPM
wget -q "https://proton.me/download/mail/linux/ProtonMail-desktop-beta.rpm" -O /tmp/ProtonMail-desktop-beta.rpm
dnf5 install -y /tmp/ProtonMail-desktop-beta.rpm
rm -f /tmp/ProtonMail-desktop-beta.rpm
}

install_proton_pass() {
# Proton Pass - Download and install RPM
wget -q "https://proton.me/download/PassDesktop/linux/x64/ProtonPass.rpm" -O /tmp/ProtonPass.rpm
dnf5 install -y /tmp/ProtonPass.rpm
rm -f /tmp/ProtonPass.rpm
}

install_cursor() {
# Cursor IDE - install RPM (avoid Flatpak issues)
CURSOR_ARCH="$(uname -m)"
case "${CURSOR_ARCH}" in
  x86_64) CURSOR_ARCH="x64" ;;
  aarch64) CURSOR_ARCH="arm64" ;;
  *)
    echo "Unsupported architecture for Cursor RPM: $(uname -m)" >&2
    exit 1
    ;;
esac
wget -q "https://api2.cursor.sh/updates/download/golden/linux-${CURSOR_ARCH}-rpm/cursor/latest" -O /tmp/cursor.rpm
DNF_NOSCRIPTS_CONF_CURSOR="$(mktemp)"
printf '[main]\ntsflags=noscripts\n' > "${DNF_NOSCRIPTS_CONF_CURSOR}"
dnf5 -c "${DNF_NOSCRIPTS_CONF_CURSOR}" install -y /tmp/cursor.rpm
rm -f "${DNF_NOSCRIPTS_CONF_CURSOR}"
rm -f /tmp/cursor.rpm
}

install_chatgpt() {
# ChatGPT Desktop / Codex App - install official RPM
# Install with tsflags=noscripts: %post runs refresh_dnf5_keys (python/libdnf5)
# and apparmor_parser without || true — can fail in container builds.
# Unlike Cursor, OpenAI ships chatgpt.repo + GPG keys in the payload; disable
# the repo so updates come from image rebuilds, not rpm-ostree/dnf layering.
CHATGPT_ARCH="$(uname -m)"
case "${CHATGPT_ARCH}" in
  x86_64) CHATGPT_RPM_ARCH="x86_64" ;;
  aarch64) CHATGPT_RPM_ARCH="aarch64" ;;
  *)
    echo "Unsupported architecture for ChatGPT RPM: ${CHATGPT_ARCH}" >&2
    exit 1
    ;;
esac
wget -q \
  "https://persistent.oaistatic.com/codex-app-prod/linux/rpm/latest/chatgpt.${CHATGPT_RPM_ARCH}.rpm" \
  -O /tmp/chatgpt.rpm
DNF_NOSCRIPTS_CONF_CHATGPT="$(mktemp)"
printf '[main]\ntsflags=noscripts\n' > "${DNF_NOSCRIPTS_CONF_CHATGPT}"
dnf5 -c "${DNF_NOSCRIPTS_CONF_CHATGPT}" install -y /tmp/chatgpt.rpm
rm -f "${DNF_NOSCRIPTS_CONF_CHATGPT}"
rm -f /tmp/chatgpt.rpm
if [ -f /etc/yum.repos.d/chatgpt.repo ]; then
  sed -i 's/^enabled=1$/enabled=0/' /etc/yum.repos.d/chatgpt.repo
fi
}

install_openlogi() {
# OpenLogi - official RPM (https://openlogi.org/#install)
# Install with tsflags=noscripts: %post runs udevadm with set -eu (no udev in
# container builds). udev rules ship in the payload and apply on first boot.
# Enable the packaged user unit globally so the HID++ agent starts at login.
OPENLOGI_ARCH="$(uname -m)"
case "${OPENLOGI_ARCH}" in
  x86_64) OPENLOGI_GH_ARCH="amd64" ;;
  aarch64) OPENLOGI_GH_ARCH="arm64" ;;
  *)
    echo "Unsupported architecture for OpenLogi RPM: ${OPENLOGI_ARCH}" >&2
    exit 1
    ;;
esac
# Write headers to a file: piping Location into awk makes awk exit early,
# curl then hits "Failed writing headers" (exit 23) and pipefail aborts the build.
OPENLOGI_HEADERS="$(mktemp)"
curl -fsSL -D "${OPENLOGI_HEADERS}" -o /dev/null https://github.com/AprilNEA/OpenLogi/releases/latest
OPENLOGI_TAG="$(awk 'tolower($1)=="location:"{gsub("\r","",$2); n=split($2,a,"/"); print a[n]; exit}' "${OPENLOGI_HEADERS}")"
rm -f "${OPENLOGI_HEADERS}"
if [ -z "${OPENLOGI_TAG}" ] || [ "${OPENLOGI_TAG}" = "latest" ]; then
  echo "Failed to resolve latest OpenLogi release tag" >&2
  exit 1
fi
wget -q \
  "https://github.com/AprilNEA/OpenLogi/releases/download/${OPENLOGI_TAG}/openlogi-${OPENLOGI_TAG}-linux-${OPENLOGI_GH_ARCH}.rpm" \
  -O /tmp/openlogi.rpm
DNF_NOSCRIPTS_CONF_OPENLOGI="$(mktemp)"
printf '[main]\ntsflags=noscripts\n' > "${DNF_NOSCRIPTS_CONF_OPENLOGI}"
dnf5 -c "${DNF_NOSCRIPTS_CONF_OPENLOGI}" install -y /tmp/openlogi.rpm
rm -f "${DNF_NOSCRIPTS_CONF_OPENLOGI}"
rm -f /tmp/openlogi.rpm
systemctl --global enable openlogi-agent.service

# Use a COPR Example:
#
# dnf5 -y copr enable ublue-os/staging
# dnf5 -y install package
# Disable COPRs so they don't end up enabled on the final image:
# dnf5 -y copr disable ublue-os/staging

#### Example for enabling a System Unit File

systemctl enable podman.socket
}

case "${1:-all}" in
  all)
    install_proton_vpn
    install_proton_mail
    install_proton_pass
    install_cursor
    install_chatgpt
    install_openlogi
    ;;
  proton-vpn) install_proton_vpn ;;
  proton-mail) install_proton_mail ;;
  proton-pass) install_proton_pass ;;
  cursor) install_cursor ;;
  chatgpt) install_chatgpt ;;
  openlogi) install_openlogi ;;
  *) echo "Unknown global build phase: $1" >&2; exit 2 ;;
esac
