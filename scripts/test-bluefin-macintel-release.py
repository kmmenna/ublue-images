import copy
import runpy
import unittest
from pathlib import Path

COMPARE = None
def digest(x):
    return "sha256:" + x * 64
OCI = "application/vnd.oci.image.manifest.v1+json"


class DecisionTest(unittest.TestCase):
    def setUp(self):
        self.old = (
            {"os": "linux", "architecture": "amd64", "created": "then",
             "rootfs": {"type": "layers", "diff_ids": [digest("a")]},
             "config": {"Env": ["EXAMPLE=one"], "Labels": {"org.opencontainers.image.version": "v1",
                "org.opencontainers.image.created": "then", "org.opencontainers.image.revision": "abc"}},
             "history": [{"created": "then", "created_by": "RUN something", "comment": "FROM 123456789abc"}]},
            {"schemaVersion": 2, "mediaType": OCI,
             "config": {"digest": digest("b"), "size": 900, "mediaType": "application/vnd.oci.image.config.v1+json"},
             "layers": [{"digest": digest("c"), "size": 100, "mediaType": "application/vnd.oci.image.layer.v1.tar+zstd"}]},
        )
        self.new = copy.deepcopy(self.old)

    def decision(self):
        return COMPARE(self.old, self.new)

    def test_only_volatile_release_fields_can_be_skipped(self):
        cfg, manifest = self.new
        cfg["created"] = "now"
        cfg["config"]["Labels"]["org.opencontainers.image.created"] = "now"
        cfg["config"]["Labels"]["org.opencontainers.image.version"] = "v2"
        cfg["history"][0].update(created="now", comment="FROM 987654321abc")
        manifest["config"].update(digest=digest("d"), size=905)
        self.assertEqual(self.decision(), "skip")

    def test_runtime_change_publishes(self):
        self.new[0]["config"]["Env"] = ["EXAMPLE=two"]
        self.assertEqual(self.decision(), "publish")

    def test_provenance_change_publishes(self):
        self.new[0]["config"]["Labels"]["org.opencontainers.image.revision"] = "new"
        self.assertEqual(self.decision(), "publish")

    def test_diffid_change_publishes(self):
        self.new[0]["rootfs"]["diff_ids"][0] = digest("d")
        self.assertEqual(self.decision(), "publish")

    def test_compressed_descriptor_change_publishes(self):
        self.new[1]["layers"][0]["digest"] = digest("d")
        self.assertEqual(self.decision(), "publish")

    def test_distribution_metadata_change_publishes(self):
        self.new[1]["annotations"] = {"example": "changed"}
        self.assertEqual(self.decision(), "publish")

    def test_unknown_history_change_publishes(self):
        self.new[0]["history"][0]["comment"] = "FROM sha256:" + "9" * 64
        self.assertEqual(self.decision(), "publish")

    def test_non_zstd_fails_closed(self):
        self.new[1]["layers"][0]["mediaType"] = "application/vnd.oci.image.layer.v1.tar+gzip"
        with self.assertRaises(ValueError):
            self.decision()

    def test_missing_layer_fails_closed(self):
        self.new[1]["layers"].clear()
        with self.assertRaises(ValueError):
            self.decision()


if __name__ == "__main__":
    COMPARE = runpy.run_path(str(Path(__file__).with_name("bluefin-macintel-release.py")))["compare"]
    unittest.main()
