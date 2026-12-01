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

Containers are published under `ghcr.io/${{ github.repository_owner }}/<package>`; the next date tag is determined from the **user’s** GHCR packages (see `scripts/get-next-tag-number.sh`).

### Aurora layer pilot (read-only)

The **Aurora layer pilot (no publish)** PR workflow preserves the existing package
installation order, but builds an alternate Containerfile with explicit Proton
VPN, Proton Mail, Proton Pass, Cursor, ChatGPT, OpenLogi, shared gaming, Aurora
variant, and final integration steps. The production Containerfile and release
workflow are unchanged by this pilot. There is no registry write, signing key,
or tag promotion. Actions artifacts contain only measurements, not image blobs.

The integrated workflow resolves one immutable upstream base for three
uncached builds: reference, repeat and a control which removes the installed
Proton VPN metapackage. It fixes the OCI/transaction timestamps and DNF
configuration path, suppresses countme during the build, and uses the checked
SQLite close after DNF phases. It preserves transaction order, package
sources, and repository signatures; the production files are untouched.

The sources still resolve independently. Per-transaction SHA-256 witnesses
cover the RPMs used by each build rather than relying only on version lists.
Different or missing witnesses make the repeat experiment inconclusive.
Local OCI exports use only Zstd level 3 and report base blob reuse, compressed
byte deltas, and path differences per custom layer. These are build and
transfer estimates, not measured desktop traffic.

The separate summary compares the reference with the published
`aurora-dx-nvidia:latest` resolved to a digest and verified with the base
branch's Cosign key. It reports:

- `would-skip`: ordered uncompressed layer hashes, normalized config, and
  distribution metadata agree with the verified baseline. Only build creation
  times and release date/version labels are ignored.
- `would-publish`: at least one of those comparisons differs.
- `unknown`: no verified/readable baseline or unsupported metadata. This
  includes a signed published baseline with any non-Zstd layers. The pilot does
  not convert that baseline or update any registry tags to make it comparable.

These decisions are **report-only**. The daily production build still resolves
floating packages and follows its existing staging, signature, and promotion
rules. The pilot does not enable a publication gate or run the more expensive
file-by-file diagnostics on every build. A real rollout should first validate
frozen input rebuilds, package and boot behavior, and compressed blob reuse.

#### Full-image pilot: remaining build state

The [first full run](https://github.com/kmmenna/ublue-images/actions/runs/46717334748)
recorded matching RPM input hashes and inventories in the reference and repeat.
The repeat still reported `would-publish`: only the gaming filesystem layer
(position 263) differed, producing one new 337,598,914-byte Zstd blob. Its
only changed file payloads were `/etc/machine-id` and
`/var/lib/systemd/random-seed`. The OCI config differences outside the DiffID
list were Buildah's local intermediate `FROM <12-hex-id>` history comments.
The RPM removal control reported `would-publish` with two changed blobs,
one from gaming and one from the removal. Migration versus the signed,
differently layered `latest` was separately reported as `would-publish`.

The next experiment retains the generic image's original empty-or-absent
machine ID and absent seed in the gaming layer itself. It refuses unexpected
pre-existing state. It only disregards paired Buildah intermediate comments
for same-workflow comparisons; actual base references, build commands,
runtime config, distribution metadata, and exact DiffIDs remain material.
The production comparison does not use this extra normalization.

#### Full-image pilot: verified result

[Run #7](https://github.com/kmmenna/ublue-images/actions/runs/46721002876)
completed after retrying the reference job, which had rejected a Proton
Mail RPM on payload SHA-256 verification. No verification was relaxed.
The final comparison used artifacts with matching RPM input SHA-256
witnesses for all three builds.

| Comparison | Decision | New Zstd blobs | New compressed bytes |
| --- | --- | ---: | ---: |
| Unchanged repeat vs. local reference | `would-skip` | 0 | 0 |
| Remove Proton VPN desktop metapackage vs. local reference | `would-publish` | 1 | 47,688,153 |
| Initial layout migration vs. Cosign-verified `latest` | `would-publish` | 11 | 2,173,725,545 |

The unchanged builds matched on ordered DiffIDs, compressed layer digests,
normalized OCI config, distribution metadata and installed RPM inventory.
The positive control changed the RPM inventory and the final integration
layer (position 265); the gaming layer no longer changed. All three builds
retained the upstream DiffIDs and reused 255 of 256 upstream compressed
blobs. These are registry blob deltas, not measured client downloads.

This proves the controls for one full Aurora experiment, not cross-variant
reproducibility or production skipping against a signed image using the new
layout. The next rollout stage should be Aurora-only, with real boot/update
checks and report-only comparisons against a signed baseline built using the
same layout. Other variants should run their own unchanged and changed
controls before automatic skipping is enabled.

### Aurora Proton VPN frozen-input experiment

The separate **Aurora Proton replay (no publish)** PR workflow isolates the
first Proton VPN layer. Its registry reference is the first signed Aurora Zstd
release after #43, `20261201.1` (`sha256:26cb54bc5aa5274c534cf4e08485352d0b8b4fca882e579675fa80be3a3d7b0b`).
The actual test builds use the same immutable upstream Aurora base for all
cases, not this already-customized release as the parent.

One disposable container resolves packages with the normal signed sources,
records the exact RPM hashes and expected inventory, and is not committed.
The [first run](https://github.com/kmmenna/ublue-images/actions/runs/46698260106)
replayed 35 exact RPMs. Without time/path controls it found 523 paths that
changed only in mtime, plus four files with different content. Fixed
`SOURCE_DATE_EPOCH`, a fixed Buildah timestamp, and a stable DNF config path
eliminated all mtime-only, RPM database and main DNF database differences.
The DNF history WAL and SHM still differed, so the layer hashes still differed.
Removing the installed VPN metapackage was detected as a real RPM change.

The follow-up uses the fixed settings for all five builds. Two are controls
without a checkpoint, two let SQLite checkpoint DNF's history WAL before
closing it, and the fifth also removes the VPN metapackage. The checkpoint
checks database integrity and verifies that logical history is unchanged.
It does not delete the database or manually remove the auxiliary files.
All installs are offline, so countme is not independently measured.
The pilot does not write to the registry, and it does not establish
reproducibility of the full image.

The [checkpoint run](https://github.com/kmmenna/ublue-images/actions/runs/46700763207)
again replayed 35 RPMs. The no-checkpoint pair differed only in DNF's WAL
and SHM. With a clean checkpoint both repeats had the same custom DiffID,
the same 64,875,450-byte Zstd blob, and no file differences. SQLite's integrity
check passed and the logical DNF history fingerprint and WAL mode were
unchanged. The actual package-removal control still produced a different
DiffID and blob. This validates only the isolated offline Proton VPN layer,
not the full Aurora build or the production publication decision.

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
