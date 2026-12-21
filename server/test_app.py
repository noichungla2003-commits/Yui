import sqlite3
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
import io
import json
import app


class DemoCases(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        old_db = app.DB
        self.addCleanup(setattr, app, 'DB', old_db)
        app.DB = str(Path(tmp.name) / 'demo.sqlite')
        app.setup()
        self.db = sqlite3.connect(app.DB)
        self.db.row_factory = sqlite3.Row
        self.addCleanup(self.db.close)

    def call(self, action, **data):
        return app.route(self.db, action, data)

    def test_acknowledgment_preserves_wait_and_submit_time(self):
        case = self.call('new', driver='Alex', body='Trailer 200 has a flat tire.')
        self.call('track', **case, status='Waiting for ETA', due='2026-11-27T19:30:00Z')
        self.call('review', **case)
        self.call('message', **case, source='Quo', body='Thanks')
        saved = self.call('state')['cases'][0]
        self.assertEqual(saved['status'], 'Waiting for ETA')
        self.assertEqual(saved['due'], '2026-11-27T19:30:00Z')
        self.assertEqual(saved['seen'], 1)
        self.call('submit', **saved)
        stamp = self.call('state')['cases'][0]['submitted']
        self.call('submit', **saved)
        self.assertTrue(stamp.endswith(' PT'))
        self.assertEqual(self.call('state')['cases'][0]['submitted'], stamp)

    def test_import_notification_and_eta_use_post_time(self):
        data = dict(driver='Alex', source='Quo', body='ETA in 25 minutes',
                    posted_ms=1735689600123)  # 2025-01-01 00:00 UTC
        saved = self.call('import_message', **data)
        self.assertEqual(saved['received'], '2025-01-01T00:00:00.123+00:00')
        eta = self.call('eta_options', received=saved['received'],
                        body=data['body'], zone='Asia/Ho_Chi_Minh')
        self.assertEqual(eta['options'][0]['clock'], '07:25')
        with self.assertRaisesRegex(ValueError, 'đã được lưu'):
            self.call('import_message', **data)
        state = self.call('state')
        self.assertEqual(len(state['cases']), 1)
        self.assertEqual(state['messages'][0]['source'], 'Quo')
        self.assertEqual(state['cases'][0]['seen'], 0)

    def test_append_preserves_report_tracking_and_shift(self):
        stamp = dict(day='2025-01-01', clock='07:30', zone='Asia/Ho_Chi_Minh')
        cid = self.call('import_message', driver='An', source='Quo', body='Tire', **stamp)['id']
        self.call('submit', id=cid, summary='Truck 001', owner='Lan')
        self.call('track', id=cid, status='Waiting', due='2030-01-02T00:00:00Z')
        before = self.call('state')['cases'][0]
        update = dict(id=cid, source='Google Chat', body='Đã gọi hỗ trợ', **stamp)
        self.call('import_message', **update)
        self.assertEqual(self.call('state')['cases'], [before])
        self.assertEqual([m['source'] for m in self.call('state')['messages']], ['Quo', 'Google Chat'])
        with self.assertRaisesRegex(ValueError, 'đã được lưu'):
            self.call('import_message', **update)
        self.call('track', id=cid, status='Đã xử lý')
        with self.assertRaisesRegex(ValueError, 'đã đóng'):
            self.call('import_message', **update)
        self.assertEqual(len(self.call('state')['messages']), 2)

    def test_reject_invalid_import_and_keep_demo(self):
        data = dict(day='2025-01-01', clock='09:00', zone='Asia/Ho_Chi_Minh',
                    driver='Minh', body='Test', source='Google Chat')
        for bad in [dict(driver=' '), dict(body=' '), dict(body='x'*6001),
                    dict(source='Gmail'), dict(id='missing'), dict(day='2099-01-01')]:
            with self.subTest(fields=bad.keys()), self.assertRaises(ValueError):
                self.call('import_message', **(data | bad))
        self.assertEqual(self.call('state')['cases'], [])
        self.call('new', driver='Alex', body='Test')
        self.assertEqual(self.call('state')['messages'][0]['source'], 'Quo demo')

    def test_reimport_updates_room(self):
        event = dict(day='2026-12-03', name='Môn A', slot='4-6', room='B-06.03', kind='Lịch học')
        first = self.call('event', **event)
        self.assertEqual(first, self.call('event', **dict(event, room='B-06.04')))
        self.assertEqual(len(self.call('state')['events']), 1)

    def test_model_cannot_add_unknown_truck_number(self):
        case = self.call('new', driver='Alex', body='Trailer 200 has a flat tire.')
        response = dict(choices=[dict(message=dict(content='Truck 999 has a flat tire.'))])
        with patch.dict('os.environ', YUI_LOCAL_MODEL='test'), patch.object(app, 'urlopen', return_value=io.BytesIO(json.dumps(response).encode())):
            with self.assertRaisesRegex(ValueError, 'số liệu'):
                self.call('ai', **case, task='Write sheet summary', draft='')


if __name__ == '__main__':
    unittest.main()
