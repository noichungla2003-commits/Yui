import sqlite3
import tempfile
import unittest
from datetime import datetime, timezone
from pathlib import Path
import app
import planner

class PlannerTests(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        previous=app.DB
        self.addCleanup(setattr,app,'DB',previous)
        app.DB=str(Path(tmp.name)/'test.db')
        app.setup()
        self.db=sqlite3.connect(app.DB)
        self.db.row_factory=sqlite3.Row
        self.addCleanup(self.db.close)

    def shift(self,start,end,day='2026-11-28',mode='Tự động'):
        planner.save_shift(self.db,dict(day=day,begin=start,finish=end,mode=mode,zone=planner.HOME))

    def state(self,clock='12:00',zone=planner.HOME):
        s=app.route(self.db,'state',{})
        return planner.enrich(self.db,s,zone,planner.wall('2026-11-28',clock,planner.HOME))

    def test_long_shift_and_travel(self):
        self.shift('05:00','18:00')
        s=self.state(zone='Asia/Singapore')['shifts'][0]
        self.assertEqual((s['label'],s['from_local'][-5:],s['to_local'][-5:]),('','06:00','19:00'))

    def test_contextual_merge(self):
        self.shift('08:00','12:00');self.shift('15:00','21:00')
        self.assertEqual([s['label'] for s in self.state()['shifts']],['Sáng','Tối'])
        self.shift('12:00','14:00')
        self.assertEqual([s['label'] for s in self.state()['shifts']],['Sáng–trưa','Trưa–chiều','Chiều–tối'])

    def test_cross_midnight_and_completion(self):
        self.shift('21:00','06:00','2026-11-27')
        case=app.route(self.db,'new',dict(driver='Alex',body='Flat tire',zone=planner.HOME,day='2026-11-28',clock='01:00'))
        before=self.state('05:59')['cases'][0]
        self.assertTrue(before['current']);self.assertEqual(before['day'],'2026-11-27')
        after=self.state('06:00')['cases'][0]
        self.assertTrue(after['past']);self.assertFalse(after['current'])
        app.route(self.db,'review',case)
        app.route(self.db,'track',dict(**case,status='Đã xử lý',due=None))
        self.assertTrue(self.state()['cases'][0]['closed_local'])

    def test_timers_and_closure(self):
        case=app.route(self.db,'new',dict(driver='Jane',body='Test'))
        for name in ['Đón hàng','ETA']:
            app.route(self.db,'timer',dict(name=name,day='2090-01-12',clock='08:30',zone=planner.HOME,cid=case['id']))
        self.assertEqual(len(self.state()['timers']),2)
        app.route(self.db,'track',dict(**case,status='Đã xử lý',due=None))
        self.assertEqual(self.state()['timers'],[])

    def test_eta_suggestions(self):
        base=planner.utc(planner.wall('2026-11-28','16:00','America/Los_Angeles'))
        explicit=planner.eta_options('Mechanic ETA 6:30 PM PT',base,'Asia/Singapore')[0]
        self.assertEqual(explicit,dict(zone='America/Los_Angeles',clock='18:30',day='2026-11-28'))
        self.assertEqual(planner.eta_options('ETA in 25 minutes',base,'Asia/Singapore')[0]['clock'],'08:25')
        self.assertEqual(planner.eta_options('Waiting for ETA',base,planner.HOME),[])

    def test_end_boundary_and_long_backlog(self):
        self.shift('05:00','18:00','2024-01-10')
        for i in range(10):
            app.route(self.db,'new',dict(driver='Demo',body=str(i),zone=planner.HOME,day='2024-01-10',clock='10:00'))
        pending=[c for c in self.state()['cases'] if c['past'] and c['status']!='Đã xử lý']
        self.assertEqual(len(pending),10)
        app.route(self.db,'track',dict(id=pending[0]['id'],status='Đã xử lý',due=None))
        self.assertEqual(sum(c['past'] and c['status']!='Đã xử lý' for c in self.state()['cases']),9)
        self.assertEqual(len(self.state()['cases']),10)

if __name__=='__main__':unittest.main()
