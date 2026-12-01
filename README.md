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

Containers are published under `ghcr.io/${{ github.repository_owner }}/<package>`; the next date tag is determined from the **user’s** GHCR packages (see `scripts/get-next-tag-number.sh`).

## Bluefin Intel Mac layer pilot (no publish)

This draft experiment applies the Aurora comparison to **bluefin-dx-macintel
only**. The production Containerfile, package scripts and release workflow
are unchanged. The workflow has read-only repository permissions and exports
OCI Zstd level-3 blobs only to the runner filesystem.

Three uncached builds use one resolved upstream digest: reference, unchanged
repeat and a control removing the installed Proton VPN desktop metapackage.
Exact ordered DiffIDs, compressed blobs, normalized config, registry metadata,
installed RPMs and package input hashes are compared. The published Bluefin
`latest` is read and verified by digest separately; it represents an initial
layout migration, not the unchanged control.

The test keeps package verification enabled. An experiment-only copy dispatches one global app at a time; a CI check compares its commands with the unmodified production script. It preserves the generic image's
empty-or-absent machine ID and absent systemd seed before committing the gaming
layer. A local copy of the Mac-specific script stabilizes its DNF configuration
and akmods output paths without skipping the Broadcom module build. The RPM
installed from the generated akmods output is witnessed, not ignored.
Different RPM bytes or missing witnesses are inconclusive. This experiment
does not prove boot, upgrade or Broadcom Wi-Fi on an actual Intel Mac.

### Bluefin pilot result: remaining Broadcom variation

[Run #4](https://github.com/kmmenna/ublue-images/actions/runs/46735845334)
built all three images and passed the final generic-state check. The repeat
kept the same RPM inventory, normalized config and distribution metadata,
but differed in layer 83: only `wl.ko.xz` and `rpmdb.sqlite` had different
file contents. Its one new compressed blob was 52,164,007 bytes. The real
removal changed the RPM inventory in the expected direction but inherited
the same independent Broadcom difference, so both controls are inconclusive.

Artifact comparison confirmed that the locally built `kmod-wl` RPM was the
only RPM SHA-256 witness that differed. In [run #5](https://github.com/kmmenna/ublue-images/actions/runs/46738929068),
the two completed image builds differed in the installed ELF's
`.note.gnu.build-id` section, not in its named code sections. Neither module
had an appended signature. The reference build stopped on a Proton Pass RPM
integrity error and then a Proton Mail download error; no comparison decision
was made for that run.

The next trial anchors the otherwise randomized internal akmods workspace and
sets stable RPM build host and build time. It patches a temporary copy of
Fedora's builder only during the pilot, keeps the real module build running
as the unprivileged akmods user, and does not change module signing or the
comparison's exact-hash requirements. The result is not yet verified. No RPM
or module contents are uploaded by these diagnostics.

### Verified Bluefin Mac Intel pilot

[Run #6](https://github.com/kmmenna/ublue-images/actions/runs/46744528726), [comparison job](https://github.com/kmmenna/ublue-images/actions/runs/46744528726/job/143016515218), tested commit `ae62f7da2f1734eba5d06e11db0f15ec6172eae2`.

| Comparison | Dry-run decision | New Zstd blobs | New compressed bytes |
|---|---|---:|---:|
| Unchanged repeat vs pilot reference | `would-skip` | 0 | 0 |
| Remove installed `proton-vpn-gnome-desktop` vs pilot reference | `would-publish` | 1 | 41,313,238 |
| Pilot reference vs signed production `latest` | `would-publish` | 11 | 1,892,381,245 |

Both controls matched the reference's exact RPM input witnesses, including
the locally rebuilt Broadcom RPM. The installed Broadcom module hashes
matched in all three builds. The repeat had identical ordered DiffIDs,
normalized config, delivery metadata and compressed blob digests. The
removal changed the RPM inventory and the DiffID for layer 84. All three
exports passed the generic machine state and base DiffID checks. This
Zstd export did not reuse upstream compressed digests (0/74); the
separate comparison against the signed production image measures an initial
layout migration, not repeat-build churn or measured update traffic.

No image was published by the pilot. Boot, upgrade, Wi-Fi and rollback on
physical Intel Mac hardware are still pending.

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
