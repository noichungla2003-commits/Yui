"""Shift dates belong to the working zone. Display dates follow the user's zone."""
from datetime import datetime, timedelta, timezone
from pathlib import Path
from zoneinfo import ZoneInfo, reset_tzpath
import re
import uuid

reset_tzpath([str(Path(__file__).resolve().parent/'data'/'zones')])
UTC=timezone.utc
HOME='Asia/Ho_Chi_Minh'
PARTS=('Sáng','Trưa','Chiều','Tối')

def utc(dt):
    return dt.astimezone(UTC).isoformat(timespec='seconds')

def instant(s):
    dt=datetime.fromisoformat(s.replace('Z','+00:00'))
    if dt.tzinfo is None: raise ValueError('Thiếu múi giờ.')
    return dt

def wall(day,clock,zone):
    naive=datetime.strptime(day+' '+clock,'%Y-%m-%d %H:%M')
    when=naive.replace(tzinfo=ZoneInfo(zone))
    if when.astimezone(UTC).astimezone(when.tzinfo).replace(tzinfo=None)!=naive:
        raise ValueError('Giờ này bị bỏ qua khi chuyển giờ mùa hè.')
    return when

def display(value,zone):
    return instant(value).astimezone(zone).strftime('%Y-%m-%d %H:%M')

def setup(db):
    db.executescript("""
    CREATE TABLE IF NOT EXISTS shifts(id INTEGER PRIMARY KEY,start TEXT NOT NULL,end TEXT NOT NULL,zone TEXT NOT NULL,mode TEXT NOT NULL, UNIQUE(start,end));
    CREATE TABLE IF NOT EXISTS timers(id TEXT PRIMARY KEY,name TEXT NOT NULL,due TEXT NOT NULL,cid TEXT);
    """)
    if 'zone' not in {r[1] for r in db.execute('PRAGMA table_info(events)')}:
        db.execute("ALTER TABLE events ADD COLUMN zone TEXT DEFAULT 'Asia/Ho_Chi_Minh'")
    columns={r[1] for r in db.execute('PRAGMA table_info(cases)')}
    for column in ('opened','closed'):
        if column not in columns: db.execute('ALTER TABLE cases ADD COLUMN '+column+' TEXT')

def intervals(s):
    zone=ZoneInfo(s['zone'])
    a=instant(s['start']).astimezone(zone); b=instant(s['end']).astimezone(zone)
    day=a.replace(hour=0,minute=0,second=0,microsecond=0)
    labels=[]
    while day<b:
        for start,end,label in [(0,5,'Tối'),(5,11,'Sáng'),(11,13,'Trưa'),(13,18,'Chiều'),(18,24,'Tối')]:
            if day+timedelta(hours=start)<b and day+timedelta(hours=end)>a and label not in labels: labels.append(label)
        day+=timedelta(days=1)
    return labels

def label(parts,blocked,manual):
    if manual=='Ẩn' or len(parts)>=3:return ''
    if manual in PARTS:return manual
    if len(parts)==1:return parts[0]
    if not blocked:
        if parts==['Sáng','Trưa']:return 'Sáng'
        if parts==['Chiều','Tối']:return 'Tối'
    return '–'.join(x.lower() if i else x for i,x in enumerate(parts))

def save_shift(db,p):
    start=wall(p['day'],p['begin'],p['zone'])
    if p['begin']==p['finish']:raise ValueError('Giờ đầu và cuối phải khác nhau.')
    day=start.date()+timedelta(days=p['finish']<p['begin'])
    end=wall(day.isoformat(),p['finish'],p['zone'])
    weeks=int(p.get('weeks',1))
    if not 1<=weeks<=52:raise ValueError('Số tuần phải từ 1 đến 52.')
    if p['mode'] not in (*PARTS,'Ẩn','Tự động'):raise ValueError('Chọn nhãn buổi hợp lệ.')
    for i in range(weeks):
        delta=timedelta(weeks=i)
        a,b=utc(start+delta),utc(end+delta)
        sid=p.get('id') if i==0 else None
        if db.execute('SELECT 1 FROM shifts WHERE start < ? AND end > ? AND id != ?', (b,a,sid or -1)).fetchone():
            raise ValueError('Có ca trùng thời gian. Hãy chọn lại khoảng giờ.')
        if sid:db.execute('UPDATE shifts SET start=?,end=?,zone=?,mode=? WHERE id=?',(a,b,p['zone'],p['mode'],sid))
        else:db.execute('INSERT INTO shifts(start,end,zone,mode) VALUES(?,?,?,?)',(a,b,p['zone'],p['mode']))

def enrich(db,state,device_zone,now=None):
    settings=state['settings']
    name=settings.get('zone') or device_zone or HOME
    zone=ZoneInfo(name)
    now=now or datetime.now(UTC)
    today=now.astimezone(zone).date().isoformat()
    shifts=[dict(r) for r in db.execute('SELECT * FROM shifts ORDER BY start')]
    blocks=set()
    for s in shifts:
        s['parts']=intervals(s)
        s['begin']=display(s['start'],ZoneInfo(s['zone']))[11:];s['finish']=display(s['end'],ZoneInfo(s['zone']))[11:]
        s['home_day']=display(s['start'],ZoneInfo(s['zone']))[:10]
        parts=set(s['parts'])
        if {'Trưa','Chiều'}<=parts or {'Sáng','Tối'}<=parts:blocks.add(s['home_day'])
    current=next((s for s in shifts if instant(s['start'])<=now<instant(s['end'])),None)
    for s in shifts:
        s['label']=label(s['parts'],s['home_day'] in blocks,s['mode'])
        s['from_local']=display(s['start'],zone);s['to_local']=display(s['end'],zone)
    first={}
    for m in state['messages']:
        first.setdefault(m['cid'],m['received'])
        m['local']=display(m['received'],zone)
    for c in state['cases']:
        received=first.get(c['id'])
        if not received:continue
        stamp=instant(received)
        shift=next((s for s in shifts if instant(s['start'])<=stamp<instant(s['end'])),None)
        c['received']=utc(stamp);c['local']=display(received,zone)
        c['day']=shift['home_day'] if shift else c['local'][:10]
        c['current']=(shift==current) if shift else (current is None and c['day']==today)
        c['past']=stamp<=now and not c['current']
        c['closed_local']=display(c['closed'],zone) if c['closed'] else None
    for e in state['events']:
        slot=e['slot']
        clock=slot[:5] if re.match(r'^\d\d:\d\d',slot) else settings.get('period'+slot.split('-')[0].strip())
        e['local_day']=e['day'];e['clock']=''
        if clock:
            try:
                start=wall(e['day'],clock,e.get('zone') or HOME)
                e['at']=utc(start);e['local_day'],e['clock']=display(e['at'],zone).split()
            except ValueError:pass
    timers=[dict(t) for t in db.execute('SELECT * FROM timers ORDER BY due')]
    for t in timers:t['local']=display(t['due'],zone)
    state.update(shifts=shifts,timers=timers,zone=name,today=today,local_now=display(utc(now),zone))
    return state

def timer(db,p):
    name=p['name'].strip()
    if not name:raise ValueError('Nhập tên cho bộ hẹn giờ.')
    due=wall(p['day'],p['clock'],p['zone'])
    if due<=datetime.now(UTC):raise ValueError('Chọn một thời điểm trong tương lai.')
    db.execute('INSERT INTO timers VALUES(?,?,?,?)',(uuid.uuid4().hex,name,utc(due),p.get('cid')))

def eta_options(text, received, zone):
    """Suggest explicit ETA times for the dispatcher to review before scheduling."""
    stamp=instant(received)
    pattern=r'\bETA\b[^\n.!?]{0,50}?\b(\d{1,2}):(\d{2})\s*(AM|PM)?\s*(PT|CT|ET|UTC)?\b'
    options=[]
    for m in re.finditer(pattern,text,re.I):
        h,minute=int(m[1]),int(m[2])
        if minute>59 or h>23 or (m[3] and not 1<=h<=12):continue
        if m[3]:h=h%12+(12 if m[3].upper()=='PM' else 0)
        target={'PT':'America/Los_Angeles','CT':'America/Chicago','ET':'America/New_York','UTC':'UTC'}.get((m[4] or '').upper(),zone)
        clock=f'{h:02}:{minute:02}'
        base=stamp.astimezone(ZoneInfo(target))
        candidate=wall(base.date().isoformat(),clock,target)
        if candidate<base.replace(second=0,microsecond=0):candidate+=timedelta(days=1)
        options.append(dict(day=candidate.date().isoformat(),clock=clock,zone=target))
    rel=re.search(r'\bETA\s*(?:is|in|:)?\s*(\d{1,3})\s*(?:min(?:ute)?s?)\b',text,re.I)
    if rel:
        candidate=(stamp+timedelta(minutes=int(rel[1]))).astimezone(ZoneInfo(zone))
        options.append(dict(day=candidate.date().isoformat(),clock=candidate.strftime('%H:%M'),zone=zone))
    return options
