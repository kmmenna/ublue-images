import sqlite3
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from proton_checkpoint import checkpoint


class CheckpointTests(unittest.TestCase):
    def test_committed_wal_rows_survive_checkpoint(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'history.sqlite'
            code = '''import os, sqlite3, sys
db = sqlite3.connect(sys.argv[1])
db.execute("PRAGMA journal_mode=WAL")
db.execute("PRAGMA wal_autocheckpoint=0")
db.execute("CREATE TABLE history (id INTEGER PRIMARY KEY, item TEXT)")
db.execute("INSERT INTO history VALUES (1, 'committed')")
db.commit()
os._exit(0)
'''
            subprocess.run([sys.executable, '-c', code, str(path)], check=True)
            self.assertGreater(Path(f'{path}-wal').stat().st_size, 0)
            checkpoint(path)
            self.assertFalse(Path(f'{path}-wal').exists())
            self.assertFalse(Path(f'{path}-shm').exists())
            with sqlite3.connect(path) as db:
                self.assertEqual(db.execute("SELECT * FROM history").fetchall(), [(1, 'committed')])
                self.assertEqual(db.execute("PRAGMA journal_mode").fetchone(), ('wal',))

    def test_missing_db_fails_without_creating_it(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'missing.sqlite'
            with self.assertRaises(sqlite3.OperationalError):
                checkpoint(path)
            self.assertFalse(path.exists())


if __name__ == '__main__':
    unittest.main()
