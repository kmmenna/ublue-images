#!/usr/bin/env python3
"""Deterministic comparison tests; all manifests and configs are inert fixtures."""
import copy
import runpy
from pathlib import Path
import unittest

compare = runpy.run_path(Path(__file__).with_name("layer-pilot-report.py"))["compare"]


def fixture():
    cfg = {
        "os": "linux", "architecture": "amd64", "created": "2026-12-01T00:00:00Z",
        "rootfs": {"type": "layers", "diff_ids": ["sha256:" + "a" * 64, "sha256:" + "b" * 64]},
        "history": [{"created": "2026-12-01T00:00:00Z", "created_by": "RUN install cursor"}],
        "config": {"Env": ["APP=one"], "Labels": {"org.opencontainers.image.version": "20261201.1", "containers.bootc": "1"}},
    }
    m = {
        "schemaVersion": 2, "mediaType": "application/vnd.oci.image.manifest.v1+json",
        "config": {"digest": "sha256:" + "c" * 64, "size": 400, "mediaType": "application/vnd.oci.image.config.v1+json"},
        "layers": [
            {"digest": "sha256:" + "1" * 64, "size": 327, "mediaType": "application/vnd.oci.image.layer.v1.tar+zstd"},
            {"digest": "sha256:" + "2" * 64, "size": 129, "mediaType": "application/vnd.oci.image.layer.v1.tar+zstd"},
        ],
    }
    return cfg, m


class Comparison(unittest.TestCase):
    def setUp(self):
        self.previous = fixture()
        self.new = copy.deepcopy(self.previous)
        self.cfg, self.manifest = self.new

    def test_same_and_release_noise(self):
        self.cfg["created"] = "2026-12-02T00:00:00Z"
        self.cfg["history"][0]["created"] = self.cfg["created"]
        self.cfg["config"]["Labels"]["org.opencontainers.image.version"] = "20261202.1"
        self.assertEqual(compare(self.previous, self.new, True)["decision"], "would-skip")

    def test_local_buildah_intermediate_comments_only(self):
        self.previous[0]["history"][0]["comment"] = "FROM 123456abcdef"
        self.cfg["history"][0]["comment"] = "FROM abcdef123456"
        self.assertEqual(compare(self.previous, self.new, True)["decision"], "would-publish")
        self.assertEqual(compare(self.previous, self.new, True, local_buildah=True)["decision"], "would-skip")
        self.cfg["history"][0]["created_by"] = "RUN install a different app"
        self.assertEqual(compare(self.previous, self.new, True, local_buildah=True)["decision"], "would-publish")
        self.cfg["history"][0]["created_by"] = self.previous[0]["history"][0]["created_by"]
        self.cfg["history"][0]["comment"] = "FROM ghcr.io/example/base@sha256:" + "a" * 64
        self.assertEqual(compare(self.previous, self.new, True, local_buildah=True)["decision"], "would-publish")

    def test_only_recompression(self):
        self.manifest["layers"][1].update(digest="sha256:" + "3" * 64, size=111)
        result = compare(self.previous, self.new, True)
        self.assertEqual(result["decision"], "would-skip")
        self.assertEqual(result["new_zstd_bytes"], 111)

    def test_real_cursor_change(self):
        self.cfg["rootfs"]["diff_ids"][1] = "sha256:" + "c" * 64
        self.manifest["layers"][1].update(digest="sha256:" + "3" * 64, size=130)
        result = compare(self.previous, self.new, True)
        self.assertEqual(result["decision"], "would-publish")
        self.assertEqual(result["new_zstd_blobs"], 1)
        self.assertEqual(result["new_zstd_bytes"], 130)

    def test_boot_metadata_and_runtime_material(self):
        self.cfg["config"]["Labels"]["containers.bootc"] = "0"
        self.assertEqual(compare(self.previous, self.new, True)["decision"], "would-publish")
        self.cfg["config"]["Labels"]["containers.bootc"] = "1"
        self.cfg["config"]["Env"] = ["APP=two"]
        self.assertEqual(compare(self.previous, self.new, True)["decision"], "would-publish")

    def test_preserve_delivery_annotations(self):
        self.manifest["layers"][1]["annotations"] = {"bootc.test": "a"}
        self.assertEqual(compare(self.previous, self.new, True)["decision"], "would-publish")

    def test_unsigned_baseline_is_unknown(self):
        self.assertIn("unknown", compare(self.previous, self.new, False)["decision"])

    def test_bad_manifest_cannot_be_equal(self):
        self.manifest["layers"].pop()
        with self.assertRaises(ValueError):
            compare(self.previous, self.new, True)

    def test_mixed_compression_is_not_comparable(self):
        self.manifest["layers"][1]["mediaType"] = "application/vnd.oci.image.layer.v1.tar+gzip"
        with self.assertRaisesRegex(ValueError, "Zstd-only pilot"):
            compare(self.previous, self.new, True)

    def test_docker_manifest_is_not_comparable(self):
        self.manifest["mediaType"] = "application/vnd.docker.distribution.manifest.v2+json"
        with self.assertRaisesRegex(ValueError, "OCI manifest"):
            compare(self.previous, self.new, True)

    def test_order_matters(self):
        self.cfg["rootfs"]["diff_ids"].reverse()
        self.manifest["layers"].reverse()
        self.assertEqual(compare(self.previous, self.new, True)["decision"], "would-publish")


if __name__ == "__main__":
    unittest.main()
