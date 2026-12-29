#!/usr/bin/env python3
# Writes Tests/CalendarCoreTests/Fixtures/rules.txt: random rules, and the days that
# python-dateutil works out for them.
import random, datetime as D
from dateutil.rrule import rrulestr
random.seed(5545); W=['MO','TU','WE','TH','FR','SA','SU']; out=[]
def pick(r,n): return ','.join(map(str,sorted(random.sample(list(r),n))))
while len(out)<600:
    f=random.choice(['DAILY','WEEKLY','MONTHLY','YEARLY']); p=['FREQ='+f]
    if random.random()<.5: p.append(f'INTERVAL={random.randint(2,5)}')
    e=random.random()
    if e<.35: p.append(f'COUNT={random.randint(1,30)}')
    elif e<.6: p.append('UNTIL=%d%02d%02d'%(random.randint(2024,2030),random.randint(1,12),random.randint(1,28)))
    if random.random()<.3: p.append('BYMONTH='+pick(range(1,13),random.randint(1,3)))
    k=random.random()
    if f=='YEARLY' and k<.15: p.append('BYWEEKNO='+pick(range(1,54),2)); random.random()<.5 and p.append('BYDAY='+','.join(random.sample(W,2)))
    elif f=='YEARLY' and k<.3: p.append('BYYEARDAY='+pick([1,59,60,100,200,-1,-60,366],2))
    elif f!='WEEKLY' and k<.5: p.append('BYMONTHDAY='+pick([1,5,13,28,29,30,31,-1,-2,-31],random.randint(1,3)))
    elif k<.85:
        d=random.sample(W,random.randint(1,4))
        if f in('MONTHLY','YEARLY') and random.random()<.5: d=[random.choice(['1','2','3','-1','-2','5'])+x for x in d]
        p.append('BYDAY='+','.join(d))
    if f!='DAILY' and any(x.startswith(('BYDAY','BYMONTHDAY')) for x in p) and random.random()<.3: p.append('BYSETPOS='+pick([1,2,-1,3],random.randint(1,2)))
    if random.random()<.2: p.append('WKST=SU')
    r=';'.join(p); s=D.datetime(random.randint(2019,2025),random.randint(1,12),random.randint(1,28)+random.choice([0,0,0]))
    # RFC 5545 takes a missing weekday from the start. dateutil takes the whole week.
    if 'BYWEEKNO' in r and 'BYDAY' not in r: continue
    # Only rules whose start is one of their own days: others differ on purpose (the start always counts).
    rule=rrulestr(r,dtstart=s); first=rule.after(s-D.timedelta(1),inc=True)
    if first is None: continue
    s=first; rule=rrulestr(r,dtstart=s)
    lo=D.datetime(2025,1,1); hi=D.datetime(2031,12,31)
    ds=[x for x in rule.between(lo,hi,inc=True)]
    if rule.after(s-D.timedelta(1),inc=True)!=s: continue
    out.append(f"{s:%Y-%m-%d}|{r}|{' '.join(x.strftime('%Y-%m-%d') for x in ds[:40])}|{len(ds)}")
print('\n'.join(out))
