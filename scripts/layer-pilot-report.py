#!/usr/bin/env python3
"""Read-only image comparison for the Bluefin Intel Mac layer pilot."""
import copy
import json
from pathlib import Path
import re
import sys

from layer_pilot_inputs import inputs_equal
from proton_layer_pilot import compare as compare_paths

BUILDAH_LOCAL_PARENT = re.compile(r"FROM [0-9a-f]{12}\Z")
DIGEST = re.compile(r"sha256:[0-9a-f]{64}\Z")
RELEASE_LABELS = ("org.opencontainers.image.created", "org.opencontainers.image.version")
OCI_MANIFEST = "application/vnd.oci.image.manifest.v1+json"
ZSTD_LAYER = "application/vnd.oci.image.layer.v1.tar+zstd"


def read(path):
    def unique(pairs):
        result = {}
        for key, value in pairs:
            if key in result:
                raise ValueError(f"duplicate field: {key}")
            result[key] = value
        return result
    return json.loads(path.read_text(), object_pairs_hook=unique)


def normalize(config):
    cfg = copy.deepcopy(config)
    if cfg["os"] != "linux" or cfg["architecture"] != "amd64":
        raise ValueError("unsupported platform")
    diffids = cfg["rootfs"]["diff_ids"]
    if cfg["rootfs"]["type"] != "layers" or not isinstance(diffids, list) or not diffids:
        raise ValueError("invalid rootfs")
    if not all(DIGEST.fullmatch(d) for d in diffids):
        raise ValueError("invalid DiffID")
    cfg.pop("created", None)
    for item in cfg.get("history", []):
        item.pop("created", None)
    labels = cfg["config"].get("Labels") or {}
    for key in RELEASE_LABELS:
        labels.pop(key, None)
    return cfg


def descriptors(manifest):
    if manifest.get("schemaVersion") != 2 or manifest.get("mediaType") != OCI_MANIFEST:
        raise ValueError("expected a single-platform OCI manifest")
    result = {}
    layers = manifest["layers"]
    for item in layers:
        if item["mediaType"] != ZSTD_LAYER:
            raise ValueError(f"Zstd-only pilot: found incompatible layer media type {item['mediaType']!r}")
        if not DIGEST.fullmatch(item["digest"]):
            raise ValueError("invalid compressed blob digest")
        digest, size = item["digest"], item["size"]
        if type(size) is not int or size <= 0 or (digest in result and result[digest] != size):
            raise ValueError("invalid descriptor length")
        result[digest] = size
    return result


def compare(previous, candidate, signed, *, local_buildah=False):
    old_cfg, new_cfg = (normalize(x[0]) for x in (previous, candidate))
    old_blobs, new_blobs = (descriptors(x[1]) for x in (previous, candidate))
    for cfg, manifest in ((old_cfg, previous[1]), (new_cfg, candidate[1])):
        if len(manifest["layers"]) != len(cfg["rootfs"]["diff_ids"]):
            raise ValueError("manifest/config layer counts do not match")
    layers_equal = old_cfg.pop("rootfs") == new_cfg.pop("rootfs")
    if local_buildah:
        # Only normalize matching-format annotations in paired same-workflow
        # builds. Keep actual FROM digests, commands and all other metadata.
        for old, new in zip(old_cfg.get("history", []), new_cfg.get("history", [])):
            if all(isinstance(i.get("comment"), str) and BUILDAH_LOCAL_PARENT.fullmatch(i["comment"])
                   for i in (old, new)):
                old.pop("comment")
                new.pop("comment")
    cfg_equal = old_cfg == new_cfg
    # Transport digest/size may differ because of compression; keep other
    # distribution metadata (annotations, media types, URLs, etc.) material.
    def delivery(manifest):
        m = copy.deepcopy(manifest)
        m["layers"] = [{k: v for k, v in d.items() if k not in ("digest", "size")} for d in m["layers"]]
        m["config"] = {k: v for k, v in m["config"].items() if k not in ("digest", "size")}
        return m
    delivery_equal = delivery(previous[1]) == delivery(candidate[1])
    novel = new_blobs.keys() - old_blobs.keys()
    largest = sorted(
        ({"position": i + 1, "digest": layer["digest"], "bytes": layer["size"]}
         for i, layer in enumerate(candidate[1]["layers"]) if layer["digest"] in novel),
        key=lambda x: x["bytes"], reverse=True,
    )[:10]
    result = "would-skip" if layers_equal and cfg_equal and delivery_equal else "would-publish"
    return {
        "decision": result if signed else "unknown (baseline not verified)",
        "ordered_diffids_equal": layers_equal,
        "normalized_config_equal": cfg_equal,
        "delivery_metadata_equal": delivery_equal,
        "new_zstd_blobs": len(novel),
        "new_zstd_bytes": sum(new_blobs[d] for d in novel),
        "largest_new_layers": largest,
        "total_candidate_zstd_bytes": sum(new_blobs.values()),
        "total_baseline_zstd_bytes": sum(old_blobs.values()),
    }


def load(directory):
    return read(directory / "config.json"), read(directory / "manifest.json")


def main(root, verified):
    candidate = load(root / "layer-pilot-reference")
    print("### Bluefin Intel Mac layer pilot (no publish)")
    print("\nCompressed byte counts reflect the local Zstd level-3 export, not measured desktop traffic.")
    for case in ("reference", "repeat", "package-control"):
        reuse = read(root / f"layer-pilot-{case}" / "base-reuse.json")
        print(f"\nUpstream blob reuse ({case}): {reuse['base_blobs_reused_in_place']}/{reuse['upstream_base_layers']}.")
    for label in ("latest", "repeat", "package-control"):
        print(f"\n#### {label}")
        try:
            if label == "latest":
                a, b = load(root / "latest"), candidate
                signed = verified
            else:
                a, b = candidate, load(root / f"layer-pilot-{label}")
                signed = True  # trusted same-run control, not a production signature
                a_rpm = (root / "layer-pilot-reference/rpm.txt").read_text()
                b_rpm = (root / f"layer-pilot-{label}/rpm.txt").read_text()
                print(f"\nRPM inventories match: **{a_rpm == b_rpm}**.")
                same_inputs = inputs_equal(root / "layer-pilot-reference/inputs", root / f"layer-pilot-{label}/inputs")
                print(f"\nResolved/local RPM input SHA-256 manifests match: **{same_inputs}**.")
            result = compare(a, b, signed, local_buildah=(label != "latest"))
            if label != "latest":
                result["rpm_input_hashes_equal"] = same_inputs
                result["rpm_inventory_equal"] = a_rpm == b_rpm
                result["raw_zstd_digests_equal"] = [d["digest"] for d in a[1]["layers"]] == [d["digest"] for d in b[1]["layers"]]
                if not same_inputs:
                    result["uncontrolled_decision"] = result["decision"]
                    result["decision"] = "inconclusive (RPM bytes differ or witnesses missing)"
                paths_a = root / "layer-pilot-reference/paths"
                paths_b = root / f"layer-pilot-{label}/paths"
                audits = {}
                for path in sorted(paths_a.glob("*.json"), key=lambda p: int(p.stem)):
                    diff = compare_paths(read(path), read(paths_b / path.name))
                    audits[path.stem] = {
                        **{key: len(value) if isinstance(value, list) else value for key, value in diff.items()},
                        "sample_payload_paths": diff["payload"][:12],
                        "sample_metadata_paths": diff["metadata"][:12],
                    }
                result["custom_layer_path_audit"] = audits
                if label == "package-control" and same_inputs and (
                    a_rpm == b_rpm or result["decision"] != "would-publish" or result["ordered_diffids_equal"]
                ):
                    raise ValueError("Expected real package control to change inventory and decision")
        except (OSError, ValueError, TypeError, KeyError, AttributeError) as err:
            result = {"decision": "unknown", "reason": str(err)}
        print("\n```json\n" + json.dumps(result, indent=2) + "\n```")


if __name__ == "__main__":
    main(Path(sys.argv[1]), sys.argv[2] == "true")
