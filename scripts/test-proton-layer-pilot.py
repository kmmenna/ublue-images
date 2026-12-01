import io
import tarfile
import unittest

from proton_layer_pilot import compare, inventory


def sample(content=b"one", mtime=42, path="usr/share/probe"):
    data = io.BytesIO()
    with tarfile.open(fileobj=data, mode="w") as archive:
        member = tarfile.TarInfo(path)
        member.size = len(content)
        member.mtime = mtime
        archive.addfile(member, io.BytesIO(content))
    data.seek(0)
    return inventory(data)


class PilotAuditTests(unittest.TestCase):
    def test_mtime_is_not_binary_change(self):
        self.assertEqual(compare(sample(), sample(mtime=43)), {
            "added": [], "removed": [], "payload": [], "mtime_only": ["usr/share/probe"], "metadata": [],
            "order_changed": False,
        })

    def test_payload_and_path_changes_are_visible(self):
        self.assertEqual(compare(sample(), sample(b"two"))["payload"], ["usr/share/probe"])
        self.assertEqual(compare(sample(), sample(path="usr/share/other"))["removed"], ["usr/share/probe"])
        self.assertEqual(compare(sample(), sample(path="usr/share/other"))["added"], ["usr/share/other"])

    def test_duplicate_paths_fail_closed(self):
        data = io.BytesIO()
        with tarfile.open(fileobj=data, mode="w") as archive:
            archive.addfile(tarfile.TarInfo("usr/share/probe"))
            archive.addfile(tarfile.TarInfo("./usr/share/probe"))
        data.seek(0)
        with self.assertRaises(ValueError):
            inventory(data)


if __name__ == "__main__":
    unittest.main()
