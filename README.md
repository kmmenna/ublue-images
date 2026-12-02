# ublue-images

Repository for my custom [Universal Blue](https://universal-blue.org/) (ublue) container images. Images are based on Bluefin DX, Aurora DX, and Bazzite DX, with layered customizations. The project builds container images for GitHub Container Registry (GHCR) and can produce bootable disk images (QCOW2, raw, ISO) via [Bootc Image Builder](https://github.com/osbuild/bootc-image-builder).

## Features

- **Multi-image matrix**: Builds several distro/variant combinations from a single repo (see `images.yaml`).
- **Layered customizations**: Global → shared (opt-out) → distro common → variant scripts in `build_files/`.
- **CI/CD**: GitHub Actions build and push images on push/PR to main; optional Cosign signing.
- **Disk images**: Optional local builds of QCOW2, raw, or anaconda ISO using Bootc Image Builder and `just`.

## Project structure

```
├── build_files/           # Image customizations (run at build time)
│   ├── global.sh          # Applied to all images
│   ├── shared/            # Shared layers (opt-out per distro in the wrapper)
│   │   └── gaming.sh      # Steam/Gamescope stack; skipped on Bazzite
│   ├── build-wrapper.sh   # Orchestrator: global → shared → distro common → variant
│   ├── build.sh           # Shim for default distro/variant
│   ├── bluefin-dx/
│   │   ├── common.sh      # Bluefin DX–specific
│   │   ├── macintel.sh
│   │   └── nvidia.sh
│   ├── aurora-dx/
│   │   ├── common.sh
│   │   └── nvidia.sh
│   └── bazzite-dx/
│       ├── common.sh
│       ├── nvidia.sh
│       └── nvidia-gnome.sh
├── disk_config/           # Bootc Image Builder configs
│   ├── disk.toml          # QCOW2/raw disk layout
│   └── iso.toml           # Anaconda ISO (IMAGE_REF replaced in CI)
├── scripts/                # CI and local tooling
│   ├── ci-matrix.sh       # Build matrix from images.yaml + changed files
│   ├── ci-disk-matrix.sh  # Matrix for disk image workflow
│   ├── list-images.sh     # List distro/variant from images.yaml
│   ├── get-image-base.sh  # Base image for a distro/variant
│   └── get-next-tag-number.sh  # Next date tag for GHCR (user packages)
├── images.yaml            # Distro/variant → base image mapping
├── Containerfile          # Multi-stage build; uses build_files via build-wrapper
├── Justfile               # Local build and disk image recipes
└── .github/workflows/
    ├── build.yml          # Build and push container images
    └── build-disk.yml     # Build disk images (QCOW2, raw, anaconda-iso)
```

## Images (distros and variants)

Defined in `images.yaml`. Every image receives **global** customizations first, then **shared** layers (unless the distro opts out), then **distro common**, then **variant-specific** (see `build_files/`).

### Global customizations (all images)

- **Cursor IDE**: installed via official RPM with `tsflags=noscripts` (avoiding Flatpak issues and install scriptlets that fail in container builds); URL/MIME handlers are registered by the final desktop/MIME DB refresh in `build-wrapper.sh`.
- **ChatGPT Desktop / Codex**: installed via official OpenAI RPM with `tsflags=noscripts`; the packaged `chatgpt.repo` is left disabled so updates come from image rebuilds, not rpm-ostree/dnf layering; scheme handlers (e.g. `codex://`) are registered by the same final DB refresh.
- **OpenLogi**: installed via official GitHub RPM with `tsflags=noscripts`; the user unit `openlogi-agent.service` is enabled globally so the HID++ agent starts at login.
- **RPM Fusion**: free and nonfree repos enabled on every image (Bluefin/ublue do not ship them by default).
- **Proton apps**: Proton VPN (GNOME desktop + daemon), Proton Mail Desktop (beta), Proton Pass (official RPMs).
- **Services**: `podman.socket` enabled.

### Shared customizations (all images except Bazzite)

- **Gaming stack**: Steam, Gamescope, GameMode, and MangoHud (`build_files/shared/gaming.sh`). Bazzite already ships this stack, so the wrapper skips it there.

### Per-image summary

| Distro      | Variant  | Base image | Customizations |
|-------------|----------|------------|----------------|
| **bluefin-dx** | macintel | `ghcr.io/ublue-os/bluefin-dx:stable` | Global + gaming + **Broadcom WiFi**: `akmods`, `broadcom-wl` (e.g. BCM4360); kernel-devel and wl kernel module built at image build time (RPM Fusion already enabled globally). |
| **bluefin-dx** | nvidia   | `ghcr.io/ublue-os/bluefin-dx-nvidia-open:stable` | Global + gaming (Nvidia stack comes from base). |
| **aurora-dx**  | nvidia   | `ghcr.io/ublue-os/aurora-dx-nvidia-open:stable` | Global + gaming (Nvidia stack comes from base). |
| **bazzite-dx** | nvidia   | `ghcr.io/ublue-os/bazzite-dx-nvidia:stable` | Global only (KDE + Nvidia open kernel module + DX tooling + gaming stack come from base). |
| **bazzite-dx** | nvidia-gnome | `ghcr.io/ublue-os/bazzite-dx-nvidia-gnome:stable` | Global only (GNOME + Nvidia open kernel module + DX tooling + gaming stack come from base). |

To add or change images, edit `images.yaml` and add or adjust scripts under `build_files/<distro>/` (`common.sh` and `<variant>.sh`).

## Prerequisites

- **Local container builds**: [Podman](https://podman.io/).
- **Justfile commands**: [just](https://github.com/casey/just).
- **Scripts**: `yq` (for `images.yaml`), `jq`, `bash`.
- **Disk images (optional)**: Root/sudo for Bootc Image Builder; `bootc-image-builder` container image (see `Justfile` / `BIB_IMAGE`).

## Local builds

List available images:

```bash
just list-images
```

Build a single container image (e.g. Bluefin DX macintel):

```bash
just build bluefin-dx macintel
```

Build all images:

```bash
just build-all
```

Default image name and tag can be set via environment variables `IMAGE_NAME` and `DEFAULT_TAG` (see top of `Justfile`).

## Disk images (QCOW2, raw, ISO)

Disk image builds require **root** (Bootc Image Builder runs privileged). Use `sudo`:

```bash
sudo just build-qcow2 bluefin-dx macintel
```

Similar commands: `build-raw`, `build-iso`. Output goes under `output/`. To run a VM from a QCOW2 image:

```bash
just run-vm-qcow2 bluefin-dx macintel
```

Or use `systemd-vmspawn`:

```bash
just spawn-vm bluefin-dx macintel
```

Configs: `disk_config/disk.toml` (QCOW2/raw), `disk_config/iso.toml` (anaconda ISO).

## Customization layers

At build time the Containerfile runs `build-wrapper.sh`, which executes in order:

1. **`global.sh`** — applied to every image.
2. **`build_files/shared/gaming.sh`** — applied to every image except Bazzite (`DISTRO` matching `bazzite-*`).
3. **`build_files/<distro>/common.sh`** — applied to all variants of that distro.
4. **`build_files/<distro>/<variant>.sh`** — applied only to that (distro, variant).
5. **Desktop/MIME DB refresh** — `update-desktop-database` and `update-mime-database`, so URL scheme handlers and MIME types from packages installed with `tsflags=noscripts` (and any future layered apps) are registered in the system caches.

Edit these scripts to add packages, repos, or other changes. The CI matrix only rebuilds images whose layers (or `Containerfile` / `images.yaml`) changed.

## CI/CD

- **`build.yml`**: On push/PR to default branch, computes which (distro, variant) pairs to build from changed files and `images.yaml`, then builds and pushes to GHCR. On the default branch (non-PR), images are tagged with a date-based tag (`YYYYMMDD.N`) and signed with Cosign if `SIGNING_SECRET` is set.
- **`build-disk.yml`**: Builds disk images (QCOW2, raw, anaconda-iso) per matrix from `scripts/ci-disk-matrix.sh`, using `disk_config/disk.toml` and `disk_config/iso.toml`.

Release manifests use OCI and Zstandard (Zstd) level 3 for image layers. The workflow checks the staged manifest before signing and promotes only the verified digest. Pull requests check compression with a local export and do not publish images.

Containers are published under `ghcr.io/${{ github.repository_owner }}/<package>`; each image has its own `YYYYMMDD.N` sequence in UTC. The workflow lists the image's GHCR tags and uses the highest suffix for the day plus one, or `.1` if the list contains none for that date. An unreadable registry tag list stops the build; register a new package before enabling automated publication. Before advancing `latest`, the workflow refuses to replace a dated tag if it already points to a different digest. This check is not an atomic registry lock: avoid writing release tags outside this workflow.

### Bluefin Mac Intel layered release

Only the `bluefin-dx/macintel` CI matrix entry uses
`Containerfile.bluefin-macintel`. It builds the normal package set, with
one layer per global application phase, then gaming, distro common and the
Intel Mac variant. The completed image must have a generic machine ID
(empty, absent, or `uninitialized`), no systemd random seed and one
Broadcom `wl` module. The Broadcom build runs as the unprivileged akmods
user with a fixed workspace, build host and build time; product image
signing remains unchanged. The fixed build epoch is independent of the
release timestamp recorded in OCI labels.

Production CI compares the exact local OCI Zstd export with the current
`latest`, by verified digest. It skips publication only when ordered
DiffIDs, compressed layer descriptors, normalized configuration and
distribution metadata match. Only the daily created/version fields and
matching-format Buildah local parent comments are ignored; actual source
and runtime metadata remain material. A missing or unverifiable baseline
stops this variant's publication. If different, CI stages and signs the
export and promotes it only if `latest` still points to the compared digest.
Pull requests do not publish. All other matrix entries retain the normal
build and publication path.

Pilot evidence: [PR #44](https://github.com/kmmenna/ublue-images/pull/44)
and the [measured controls](https://github.com/kmmenna/ublue-images/actions/runs/46744528726).
The [signed reference build](https://github.com/kmmenna/ublue-images/actions/runs/46753559725)
was confirmed on an Intel Mac after update and reboot, with Wi-Fi working.
Rollback was not needed. The Proton VPN removal was a pilot control only.

## Verifying image signatures

If images are signed with Cosign, you can verify them using the public key in the repo:

```bash
cosign verify --key cosign.pub ghcr.io/<owner>/<image>:<tag>
```

## Justfile reference

| Command | Description |
|--------|-------------|
| `just list-images` | List distro/variant from `images.yaml` |
| `just build <distro> <variant>` | Build one container image |
| `just build-all` | Build all images |
| `just build-qcow2/raw/iso <distro> <variant>` | Build container + disk image |
| `just run-vm-qcow2/raw/iso <distro> <variant>` | Run VM from disk image |
| `just spawn-vm <distro> <variant>` | Run with systemd-vmspawn |
| `just lint` | Run shellcheck on shell scripts |
| `just format` | Run shfmt on shell scripts |
| `just check` / `just fix` | Check/fix Justfile syntax |
| `just clean` | Remove build artifacts |

## License

See [LICENSE](LICENSE).
