"""Compare a local Mac Intel export to an already authenticated OCI baseline."""
import argparse
import copy
import json
import re
from pathlib import Path

DIGEST = re.compile(r"sha256:[0-9a-f]{64}\Z")
LOCAL_PARENT = re.compile(r"FROM [0-9a-f]{12}\Z")
OCI_MANIFEST = "application/vnd.oci.image.manifest.v1+json"
OCI_CONFIG = "application/vnd.oci.image.config.v1+json"
ZSTD_LAYER = "application/vnd.oci.image.layer.v1.tar+zstd"
VOLATILE_LABELS = ("org.opencontainers.image.created", "org.opencontainers.image.version")


def valid_digest(value):
    return isinstance(value, str) and DIGEST.fullmatch(value)


def validate(image):
    config, manifest = image
    if config.get("os") != "linux" or config.get("architecture") != "amd64":
        raise ValueError("expected linux/amd64 image config")
    if not isinstance(config.get("config"), dict):
        raise ValueError("expected runtime configuration")
    rootfs = config.get("rootfs", {})
    diffids = rootfs.get("diff_ids")
    layers = manifest.get("layers")
    if rootfs.get("type") != "layers" or not isinstance(diffids, list) or not diffids or not all(map(valid_digest, diffids)):
        raise ValueError("invalid ordered DiffIDs")
    if manifest.get("schemaVersion") != 2 or manifest.get("mediaType") != OCI_MANIFEST:
        raise ValueError("expected single-platform OCI manifest")
    if not isinstance(layers, list) or len(diffids) != len(layers):
        raise ValueError("manifest/config layer counts do not match")
    for desc, media in [(manifest.get("config"), OCI_CONFIG), *((d, ZSTD_LAYER) for d in layers)]:
        if not isinstance(desc, dict) or desc.get("mediaType") != media:
            raise ValueError(f"expected descriptor with mediaType {media}")
        if not valid_digest(desc.get("digest")) or type(desc.get("size")) is not int or desc["size"] <= 0:
            raise ValueError("invalid descriptor digest or size")


def compare(baseline, candidate):
    validate(baseline)
    validate(candidate)
    old, new = [copy.deepcopy(item) for item in (baseline, candidate)]
    for cfg, manifest in (old, new):
        cfg.pop("created", None)
        for item in cfg.get("history", []):
            item.pop("created", None)
        labels = cfg["config"].get("Labels") or {}
        for label in VOLATILE_LABELS:
            labels.pop(label, None)
        # The config digest/size can change with the allowlisted fields above.
        # Do not normalize, reorder, or discard any layer descriptor.
        for key in ("digest", "size"):
            del manifest["config"][key]
    for a, b in zip(old[0].get("history", []), new[0].get("history", [])):
        if all(isinstance(x.get("comment"), str) and LOCAL_PARENT.fullmatch(x["comment"]) for x in (a, b)):
            del a["comment"]
            del b["comment"]
    return "skip" if old == new else "publish"


def read(path):
    def unique(pairs):
        result = {}
        for key, value in pairs:
            if key in result:
                raise ValueError(f"duplicate field: {key}")
            result[key] = value
        return result
    return json.loads(path.read_text(), object_pairs_hook=unique)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_subparsers(dest="mode", required=True)
    check = modes.add_parser("validate")
    check.add_argument("candidate", type=Path)
    decide = modes.add_parser("decide")
    decide.add_argument("baseline", type=Path)
    decide.add_argument("candidate", type=Path)
    args = parser.parse_args()

    def load(folder):
        return (read(folder / "config.json"), read(folder / "manifest.json"))

    candidate = load(args.candidate)
    if args.mode == "validate":
        validate(candidate)
    else:
        print(compare(load(args.baseline), candidate))


if __name__ == "__main__":
    main()
