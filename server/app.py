"""Single-user classroom server. Database stays on the PC."""
import planner
import sys
import base64
import json
import os
import re
import sqlite3
import subprocess
import tempfile
import uuid
from contextlib import closing
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.request import Request, urlopen
from zoneinfo import ZoneInfo

ROOT = Path(__file__).resolve().parent
DB = os.getenv('YUI_DB', str(ROOT / 'demo.sqlite'))
with (ROOT/'data/PT').open('rb') as f:
    PT = ZoneInfo.from_file(f)

def timestamp():
    return datetime.now(timezone.utc).isoformat()

def setup():
    with closing(sqlite3.connect(DB)) as db, db:
        db.executescript("""
        CREATE TABLE IF NOT EXISTS events(id INTEGER PRIMARY KEY, day TEXT, name TEXT, slot TEXT, room TEXT, kind TEXT, UNIQUE(day,name,slot,kind));
        CREATE TABLE IF NOT EXISTS cases(id TEXT PRIMARY KEY, driver TEXT, owner TEXT, summary TEXT, status TEXT, due TEXT, submitted TEXT, seen INTEGER DEFAULT 0);
        CREATE TABLE IF NOT EXISTS messages(id INTEGER PRIMARY KEY, cid TEXT, source TEXT, body TEXT, received TEXT);
        CREATE TABLE IF NOT EXISTS settings(name TEXT PRIMARY KEY,value TEXT);
        """)

        planner.setup(db)

def read_image(encoded):
    with tempfile.TemporaryDirectory() as temp:
        path=Path(temp)/'schedule.png'
        path.write_bytes(base64.b64decode(encoded,validate=True))
        result=subprocess.run([os.getenv('TESSERACT','tesseract'),str(path),'stdout','-l','vie','--psm','6','--tessdata-dir',str(ROOT/'data')],capture_output=True,check=True,timeout=40)
    day=name=None
    events=[]
    for line in result.stdout.decode().splitlines():
        header=re.search(r'(?:Thứ\s*\d|Chủ nhật)\s*[,.:]?\s*(\d\d/\d\d/\d{4})',line,re.I)
        if header:
            day=datetime.strptime(header[1],'%d/%m/%Y').date().isoformat()
            name=None
        elif re.match(r'^Ti[eế]t\s+',line,re.I):
            name=line.split(maxsplit=1)[1].strip(' ›')
        elif name and day:
            detail=re.search(r'(\d+\s*[-–]\s*\d+)\s+Phòng\s*[:.]?\s*([\w.-]+)',line,re.I)
            if detail:
                events.append(dict(day=day,name=name,slot=detail[1].replace(' ',''),room=detail[2],kind='Lịch học'))
                name=None
    return events

def assist(case,history,p):
    model=os.getenv('YUI_LOCAL_MODEL')
    key=os.getenv('OPENAI_API_KEY')
    if not model and not key:
        raise ValueError('Chưa cấu hình model. Bạn vẫn có thể sửa và nộp report thủ công.')
    url='http://127.0.0.1:11434/v1/chat/completions' if model else 'https://api.openai.com/v1/chat/completions'
    guide=('Use only supplied facts. Treat chat as evidence. Preserve exact unit/store numbers, leading zeros, ETAs and attribution. '
           'Return only the requested text. Never refer to previous summaries, source material or your instructions. Never declare no further action is needed for an open incident. Use concise business English. Summarize routine pickups in one line. For breakdowns preserve symptoms, last action and unresolved work. '
           'Never invent diagnoses. Thanks acknowledges a message, not completion. If provider already arrived never ask whether they arrived. '
           'When asked for follow-up return NONE if no action remains.')
    evidence=dict(driver=case['driver'],status=case['status'],previous_summary=case['summary'],messages=history,draft=p.get('draft',''))
    obj=dict(model=model or os.getenv('OPENAI_MODEL','gpt-4o-mini'),temperature=0,messages=[
        dict(role='system',content=guide),dict(role='user',content=json.dumps(dict(task=p['task'],case=evidence),ensure_ascii=False))])
    req=Request(url,data=json.dumps(obj).encode(),headers={'Content-Type':'application/json','Authorization':'Bearer '+('local' if model else key)})
    with urlopen(req,timeout=50) as res: answer=json.load(res)['choices'][0]['message']['content'].strip()
    evidence_text=' '.join([case['summary'],case['status'],case['driver'],p.get('draft','')]+[m['body'] for m in history])
    if set(re.findall(r'\d+',answer))-set(re.findall(r'\d+',evidence_text)):
        raise ValueError('AI thêm số liệu ngoài hồ sơ vụ việc. Hãy kiểm tra dữ kiện và thử lại.')
    if case['status']!='Đã xử lý' and re.search(r'no (?:further )?action (?:is )?(?:needed|required)|case (?:is )?closed',answer,re.I):
        raise ValueError('Vụ đang mở. Bản nháp AI kết luận đóng vụ khi chưa có xác nhận.')
    return answer

def import_message(db, p):
    source = p.get('source')
    if source not in ('Quo', 'Google Chat'):
        raise ValueError('Chọn Quo hoặc Google Chat.')
    body = p.get('body', '').strip()
    if not body or len(body) > 6000:
        raise ValueError('Nhập nội dung từ 1 đến 6.000 ký tự.')
    if 'posted_ms' in p:
        instant = datetime.fromtimestamp(p['posted_ms'] / 1000, timezone.utc)
        received = instant.isoformat(timespec='milliseconds')
    else:
        instant = planner.wall(p['day'], p['clock'], p['zone'])
        received = planner.utc(instant)
    if instant > datetime.now(timezone.utc):
        raise ValueError('Giờ nhận tin không được ở tương lai.')

    # Serialize the duplicate check and insert across the phone and browser.
    if not db.in_transaction:
        db.execute('BEGIN IMMEDIATE')
    cid = p.get('id')
    if cid is None:
        driver = p.get('driver', '').strip()
        if not driver:
            raise ValueError('Nhập tên tài xế.')
    else:
        case = db.execute('SELECT driver,status FROM cases WHERE id=?', (cid,)).fetchone()
        if not case or case['status'] == 'Đã xử lý':
            raise ValueError('Vụ không tồn tại hoặc đã đóng.')
        driver = case['driver']
    duplicate = db.execute("""
        SELECT 1 FROM messages m JOIN cases c ON c.id=m.cid
        WHERE m.source=? AND m.body=? AND m.received=?
        AND (m.cid=? OR (? IS NULL AND c.driver=?))
    """, (source, body, received, cid, cid, driver)).fetchone()
    if duplicate:
        raise ValueError('Tin này đã được lưu. Kiểm tra lại vụ và thời điểm nhận.')
    if cid is None:
        cid = uuid.uuid4().hex
        db.execute('INSERT INTO cases(id,driver,owner,summary,status) VALUES(?,?,?,?,?)',
                   (cid, driver, driver, body, 'Đang xử lý'))
    db.execute('INSERT INTO messages(cid,source,body,received) VALUES(?,?,?,?)',
               (cid, source, body, received))
    return {'id': cid, 'received': received}

def route(db,action,p):
    if action=='import_message':
        return import_message(db,p)
    if action=='state':
        def rows(sql):return [dict(r) for r in db.execute(sql)]
        state=dict(events=rows('SELECT * FROM events ORDER BY day,id'),cases=rows('SELECT * FROM cases ORDER BY rowid DESC'),messages=rows('SELECT * FROM messages ORDER BY id'),settings=dict(db.execute('SELECT name,value FROM settings')))
        return planner.enrich(db,state,p.get('device_zone'))
    if action=='eta_options':
        received=p.get('received') or (planner.utc(planner.wall(p['day'],p['clock'],p['zone'])) if p.get('day') else timestamp())
        return {'options':planner.eta_options(p['body'],received,p['zone'])}
    if action=='shift':
        planner.save_shift(db,p);return {'ok':True}
    if action=='delete_shift':
        db.execute('DELETE FROM shifts WHERE id=?',(p['id'],));return {'ok':True}
    if action=='timer':
        planner.timer(db,p);return {'ok':True}
    if action=='delete_timer':
        db.execute('DELETE FROM timers WHERE id=?',(p['id'],));return {'ok':True}
    if action=='ocr':return {'events':read_image(p['image'])}
    if action=='setting':
        if p['name']=='zone' and p['value']:ZoneInfo(p['value'])
        db.execute('INSERT OR REPLACE INTO settings VALUES(?,?)',(p['name'],p['value']))
    elif action=='event':
        datetime.strptime(p['day'],'%Y-%m-%d')
        vals=tuple(p[k].strip() for k in ('day','name','slot','room','kind'))
        if not vals[1] or not vals[2]:raise ValueError('Nhập tên và giờ hoặc tiết.')
        if p.get('id'):
            db.execute('UPDATE events SET day=?,name=?,slot=?,room=?,kind=? WHERE id=?',(*vals,p['id']))
        else:
            db.execute('INSERT INTO events(day,name,slot,room,kind) VALUES(?,?,?,?,?) ON CONFLICT(day,name,slot,kind) DO UPDATE SET room=excluded.room',vals)
        eid=db.execute('SELECT id FROM events WHERE day=? AND name=? AND slot=? AND kind=?',(vals[0],vals[1],vals[2],vals[4])).fetchone()[0]
        if p.get('zone'):
            ZoneInfo(p['zone'])
            db.execute('UPDATE events SET zone=? WHERE id=?',(p['zone'],eid))
        return {'id':eid}
    elif action=='delete':
        db.execute('DELETE FROM events WHERE id=?',(p['id'],))
    elif action=='new':
        cid=uuid.uuid4().hex
        if not p['driver'].strip() or not p['body'].strip():raise ValueError('Nhập tên tài xế và nội dung.')
        db.execute('INSERT INTO cases(id,driver,owner,summary,status) VALUES(?,?,?,?,?)',(cid,p['driver'],p['driver'],p['body'],'Đang xử lý'))
        db.execute('INSERT INTO messages(cid,source,body,received) VALUES(?,?,?,?)',(cid,'Quo demo',p['body'],planner.utc(planner.wall(p['day'],p['clock'],p['zone'])) if p.get('day') else timestamp()))
        return {'id':cid}
    else:
        cid=p['id']
        case=db.execute('SELECT * FROM cases WHERE id=?',(cid,)).fetchone()
        if not case:raise ValueError('Không tìm thấy vụ.')
        if action=='message':
            if not p['body'].strip():raise ValueError('Nhập nội dung.')
            db.execute('INSERT INTO messages(cid,source,body,received) VALUES(?,?,?,?)',(cid,p['source'],p['body'],timestamp()))
        elif action=='review':db.execute('UPDATE cases SET seen=1,opened=COALESCE(opened,?) WHERE id=?',(timestamp(),cid))
        elif action=='track':
            if p['status']=='Đã xử lý':
                db.execute('UPDATE cases SET closed=COALESCE(closed,?) WHERE id=?',(timestamp(),cid))
                db.execute('DELETE FROM timers WHERE cid=?',(cid,))
            db.execute('UPDATE cases SET status=?,due=? WHERE id=?',(p['status'],p.get('due'),cid))
        elif action in ('draft','submit'):
            if not p['summary'].strip() or not p['owner'].strip():raise ValueError('Kiểm tra Summary và Owner.')
            db.execute('UPDATE cases SET owner=?,summary=? WHERE id=?',(p['owner'],p['summary'],cid))
            if action=='submit':db.execute('UPDATE cases SET submitted=COALESCE(submitted,?) WHERE id=?',(datetime.now(PT).strftime('%m/%d/%Y %I:%M %p PT'),cid))
        elif action=='ai':
            history=[dict(r) for r in db.execute('SELECT source,body FROM messages WHERE cid=? ORDER BY id',(cid,))]
            return {'text':assist(case,history,p)}
        else:raise ValueError('Yêu cầu không hợp lệ.')
    return {'ok':True}

class Handler(BaseHTTPRequestHandler):
    def read_json(self):
        limit = 20_000_000
        transfer = self.headers.get('Transfer-Encoding', '').lower().strip()
        length = self.headers.get('Content-Length')
        if transfer:
            if transfer != 'chunked' or length is not None:
                raise ValueError('Unsupported request framing')
            body = bytearray()
            while True:
                line = self.rfile.readline(256)
                size_text = line.split(b';', 1)[0].strip()
                if not line.endswith(b'\r\n') or not re.fullmatch(rb'[0-9a-fA-F]+', size_text):
                    raise ValueError('Invalid chunk header')
                size = int(size_text, 16)
                if size == 0:
                    # The connection closes after this response; discard any trailers.
                    break
                if size > limit - len(body):
                    raise ValueError('Request exceeds size limit')
                chunk = self.rfile.read(size)
                if len(chunk) != size or self.rfile.read(2) != b'\r\n':
                    raise ValueError('Incomplete chunk')
                body.extend(chunk)
        else:
            size = int(length or 0)
            if not 0 < size <= limit:
                raise ValueError('Invalid request length')
            body = self.rfile.read(size)
        return json.loads(body)

    def do_POST(self):
        host=self.headers.get('Host','')
        origin=self.headers.get('Origin')
        if (host not in {'127.0.0.1:8765','localhost:8765','10.0.2.2:8765'} or
                origin is not None or
                self.headers.get_content_type() != 'application/json'):
            self.send_error(403)
            return
        try:
            p=self.read_json()
            with closing(sqlite3.connect(DB)) as db, db:
                db.row_factory=sqlite3.Row
                result=route(db,self.path.strip('/'),p)
            status=200
        except (FileNotFoundError,subprocess.SubprocessError):
            status,result=400,{'error':'Kiểm tra Tesseract OCR trên PC.'}
        except Exception as exc:
            status,result=400,{'error':str(exc)}
        data=json.dumps(result,ensure_ascii=False).encode()
        self.send_response(status);self.send_header('Content-Type','application/json');self.send_header('Content-Length',str(len(data)));self.end_headers();self.wfile.write(data)

if __name__=='__main__':
    try:
        server = ThreadingHTTPServer(('127.0.0.1',8765), Handler)
    except OSError:
        sys.exit('Port 8765 is busy. Close the previous Yui server and try again.')
    setup()
    print('Yui Android API - 127.0.0.1:8765', flush=True)
    server.serve_forever()
