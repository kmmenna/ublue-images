import tempfile
import unittest
from pathlib import Path

from layer_pilot_inputs import inputs_equal


class InputsTests(unittest.TestCase):
    def test_same_version_changed_bytes_is_not_equal(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            a, b = root / 'a', root / 'b'
            for path in (a, b):
                path.mkdir()
            for path, sha in ((a, 'a'*64), (b, 'b'*64)):
                (path / 'vpn.0.sha256').write_text(f'{sha}  same.rpm\n')
            self.assertFalse(inputs_equal(a, b))
            (b / 'vpn.0.sha256').write_text((a / 'vpn.0.sha256').read_text())
            self.assertTrue(inputs_equal(a, b))
            (b / 'vpn.1.sha256').touch()
            self.assertFalse(inputs_equal(a, b))

    def test_missing_witness_is_not_equal(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.assertFalse(inputs_equal(Path(tmp), Path(tmp)))


if __name__ == '__main__':
    unittest.main()
