"""Offline tests for finalizing a quiescent RPM SQLite database."""
import hashlib
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile
import unittest

HELPER = Path(__file__).resolve().parents[1] / "build_files/bluefin-macintel-layered/rpmdb-checkpoint.py"


class CheckpointTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.db = Path(tmp.name) / "rpmdb.sqlite"
        self.wal = self.db.with_suffix(".sqlite-wal")
        self.shm = self.db.with_suffix(".sqlite-shm")

    def make(self, checkpoint):
        # Simulate an installer that has exited but leaves both SQLite sidecars behind.
        subprocess.run([sys.executable, "-c", '''
import os, sqlite3, sys
db = sqlite3.connect(sys.argv[1])
assert db.execute("PRAGMA journal_mode=WAL").fetchone() == ("wal",)
db.execute("CREATE TABLE Packages (id INTEGER PRIMARY KEY)")
db.execute("INSERT INTO Packages VALUES (1)")
db.commit()
if sys.argv[2] == "True":
    assert db.execute("PRAGMA wal_checkpoint(TRUNCATE)").fetchone() == (0, 0, 0)
os._exit(0)
''', str(self.db), str(checkpoint)], check=True)

    def run_helper(self):
        return subprocess.run([sys.executable, str(HELPER), str(self.db)],
                              capture_output=True, text=True)

    def hash(self):
        return hashlib.sha256(self.db.read_bytes()).digest()

    def test_empty_wal_is_cleaned_without_changing_main_db(self):
        self.make(checkpoint=True)
        self.assertTrue(self.shm.exists())
        self.assertEqual(self.wal.stat().st_size, 0)
        old = self.hash()
        result = self.run_helper()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(self.shm.exists())
        self.assertFalse(self.wal.exists())
        self.assertEqual(self.hash(), old)
        self.assertEqual(self.run_helper().returncode, 0)  # idempotent

    def test_nonempty_wal_is_not_touched(self):
        self.make(checkpoint=False)
        original = self.db.read_bytes(), self.wal.read_bytes(), self.shm.read_bytes()
        self.assertGreater(len(original[1]), 0)
        result = self.run_helper()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("nonempty RPM WAL", result.stderr)
        self.assertEqual(original, (self.db.read_bytes(), self.wal.read_bytes(), self.shm.read_bytes()))

    def test_sidecar_symlink_is_refused(self):
        self.make(checkpoint=True)
        self.shm.unlink()
        self.shm.symlink_to(self.db)
        result = self.run_helper()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("not a regular file", result.stderr)
        self.assertTrue(self.shm.is_symlink())


if __name__ == "__main__":
    unittest.main()
