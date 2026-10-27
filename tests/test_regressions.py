import sys
import unittest
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'scripts'))
import fetcher
import storage
import daily_update
from datetime import datetime, timezone
import tempfile
import json

class RegressionTests(unittest.TestCase):
    def test_deadline_timezone(self):
        for label, offset in [('UTC', 0), ('AoE', -43200), ('UTC+5:30', 19800), ('UTC-12', -43200)]:
            parsed = fetcher.parse_deadline_date(f'Deadline ({label}): 2026-10-12 23:59:59')
            self.assertEqual(parsed.utcoffset().total_seconds(), offset)
        self.assertIsNone(fetcher.parse_deadline_date('Deadline (unknown): 2026-10-12 23:59:59'))

    def test_atomic_cache(self):
        with tempfile.TemporaryDirectory() as folder:
            target = str(Path(folder) / 'data.json')
            storage.atomic_json(target, {'items': [1]})
            self.assertEqual(json.loads(Path(target).read_text()), {'items': [1]})
            self.assertEqual(len(list(Path(folder).iterdir())), 1)

    def test_notification_escaping(self):
        with patch('daily_update.subprocess.run') as run:
            daily_update.notify('A "title"', 'quoted " text \\ test\nnext')
            script = run.call_args[0][0][2]
            self.assertIn('\\"title\\"', script)
            self.assertIn('\\\\ test', script)

    def test_expired_cache_not_notified(self):
        now = datetime.now(timezone.utc)
        prefs = dict(storage.DEFAULT_PREFERENCES)
        entry = {'conference': 'TEST', 'type': 'Paper Submission', 'ccf': {'ccf':'A'}, 'deadline_ts': now.timestamp() - 10}
        self.assertEqual(storage.get_upcoming([entry], prefs, now), [])

if __name__ == '__main__': unittest.main()
