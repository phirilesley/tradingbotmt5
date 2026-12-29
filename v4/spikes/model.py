"""Closed candle research only. No order interface or Telegram credentials."""
import csv, datetime as dt, json, re, math
from pathlib import Path
import numpy as np

ZIM=dt.timezone(dt.timedelta(hours=2))
def stamp(s):
    return int(dt.datetime.fromisoformat(s).replace(tzinfo=ZIM).timestamp())
def local(t):
    return dt.datetime.fromtimestamp(int(t),ZIM).strftime('%Y-%m-%d %H:%M')
def save(path,fields,rows):
    tmp=path.with_suffix('.tmp')
    with tmp.open('w',newline='',encoding='utf8') as f:
        writer=csv.DictWriter(f,fieldnames=fields.split(),extrasaction='ignore')
        writer.writeheader()
        writer.writerows(rows)
    tmp.replace(path)

def calls(export=None):
    out=[]
    if export and (export.parent/'manual.csv').exists():
        with (export.parent/'manual.csv').open(encoding='utf-8-sig') as f:
            for row in csv.DictReader(f):
                if row['side'] not in ('BUY','SELL') or not re.fullmatch(r'(Boom|Crash) [0-9]+ Index',row['symbol']):
                    raise ValueError('Invalid manual signal')
                out.append((stamp(row['time']),row['symbol'],1 if row['side']=='BUY' else -1,
                            'inferred date' if row['inferred']=='1' else 'minute only'))
    if not export or not export.exists(): return out
    channel=json.loads(export.read_text(encoding='utf-8-sig'))
    if channel.get('name','').strip().casefold()!='spike empire fx channel':
        raise ValueError('Use the single Spike Empire Fx Channel JSON export')
    for m in channel['messages']:
        text=m.get('text','')
        if isinstance(text,list):
            text=''.join(x if isinstance(x,str) else x.get('text','') for x in text)
        if m.get('type')!='message' or 'reply_to_message_id' in m or 'forwarded_from' in m: continue
        hit=re.search(r'\bthe\s+system\s+said\s+(buy|sell)\s+((?:max\s+)?(?:boom|crash|gainx|painx))\s*(\d{2,4})\b',text,re.I)
        if not hit: continue
        side,name,n=hit.groups()
        sym=' '.join(name.title().split())+' '+n+' Index'
        t=int(m['date_unixtime'])
        out=[x for x in out if not (x[0]//60==t//60 and x[1]==sym)]
        out.append((t,sym,1 if side.lower()=='buy' else -1,'edited - exclude' if m.get('edited') or m.get('edited_unixtime') else 'original'))
    return sorted(set(out))

def ema(a,n):
    out=np.empty(len(a))
    value=a[0]
    for i,x in enumerate(a):
        value+=(x-value)*2/(n+1)
        out[i]=value
    return out

def signals(b,d):
    # Index i represents the first quote AFTER the signal candle.
    t=b['time']; c=b['close']
    smooth=ema(ema(ema(c,14),14),14)
    trix=np.diff(smooth,prepend=smooth[0])/np.r_[smooth[0],smooth[:-1]]
    osc=d*(trix-ema(trix,8))
    # Aggregate only complete M5 and H1 candles anchored to UTC boundaries.
    def group(n):
        j=np.flatnonzero(t%(60*n)==0)
        j=j[j+n<=len(t)]
        j=j[t[j+n-1]-t[j]==(n-1)*60]
        return j,np.searchsorted(t[j]+60*n,t,side='right')-1
    h,k=group(60)
    m,r=group(5)
    if len(h)<25 or len(m)<12: raise ValueError('Insufficient history')
    hc=c[h+59]
    trend=d*(hc-ema(hc,20))
    lows=b['low'] if d==1 else -b['high']
    levels=np.minimum.reduce([lows[m+x] for x in range(5)])
    # Previous 12 M5 candles, excluding the one containing the signal.
    edge=np.min(np.lib.stride_tricks.sliding_window_view(levels,12),axis=1)
    volatility=np.maximum(b['high']-b['low'],np.abs(c-np.roll(c,1)))
    atr=np.convolve(volatility,np.ones(14)/14,'valid')
    out={}
    for i in range(1500,len(t)):
        if k[i]<20 or r[i-1]<11 or t[i]-t[i-1500]!=90000: continue
        if trend[k[i]]<=0 or not (osc[i-2]<=0<osc[i-1]): continue
        a=atr[i-16]
        if a<=0 or volatility[i-1]>2.5*a: continue
        level=edge[r[i-1]-11]
        swing=min(lows[i-5:i])
        # Retest near prior support/resistance, then a confirmed turn.
        if abs(swing-level)>.5*a or d*c[i-1]<=level: continue
        out[int(t[i])]=i
    return out

def plan(b,i,d,spec,quote=None):
    step,minimum,clearance,floor,point=spec
    spread=max(floor,b['spread'][i-1]*point)
    bid,ask=quote if quote else (b['open'][i],b['open'][i]+spread)
    entry=ask if d>0 else bid
    guard=clearance+max(ask-bid,20*point)+point
    stop=min(min(b['low'][i-5:i])-point,bid-guard) if d>0 else max(max(b['high'][i-5:i])+spread+point,ask+guard)
    stop=(math.floor(stop/point) if d>0 else math.ceil(stop/point))*point
    # Use the minimum lot only. Reserve 10 points each way, no commission assumed.
    risk=minimum*(abs(entry-stop)+20*point)
    target=entry+d*(3*risk/minimum+20*point)
    target=(math.ceil(target/point) if d>0 else math.floor(target/point))*point
    return entry,stop,target,risk

def score(b,i,d,spec):
    if i<5 or i+30>=len(b) or b['time'][i+30]-b['time'][i-5]!=2100:
        return {'status':'incomplete'}
    step,lots,_,floor,point=spec
    entry,stop,tp,risk=plan(b,i,d,spec)
    row=dict(entry=round(entry,4),stop=round(stop,4),target=round(tp,4),lots=lots,risk=round(risk,4))
    worst=0
    for j in range(i,i+30):
        off=max(floor,b['spread'][j-1]*point) if d<0 else 0
        low,high=b['low'][j]+off,b['high'][j]+off
        worst=min(worst,d*((low if d>0 else high)-entry)*lots)
        if (low<=stop if d>0 else high>=stop):
            exitprice=min(stop,b['open'][j]+off) if d>0 else max(stop,b['open'][j]+off)
            reason='SL'
            break
        if (high>=tp if d>0 else low<=tp):
            exitprice=tp
            reason='TP'
            break
    else:
        exitprice=b['open'][i+30]+(max(floor,b['spread'][i+29]*point) if d<0 else 0)
        reason='time'
    row.update(status='over budget' if risk>2 else 'scored',exit=reason,
               pnl=round((d*(exitprice-entry)-20*point)*lots,4),end=local(b['time'][j]+60),
               adverse_bar=round(worst,4))
    return row
