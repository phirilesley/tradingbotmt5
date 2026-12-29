"""Read-only Deriv demo scanner and local Telegram Desktop JSON evaluator."""
import argparse, os, time, html, subprocess
from model import calls, local, plan, save, score, signals, stamp, Path, np, csv
import MetaTrader5 as mt

SYMS={'Boom 500 Index':1,'Crash 500 Index':-1,'Crash 100 Index':-1}
FIELDS='source signal symbol direction basis first_quote entry lots stop target risk status exit pnl adverse_bar end'
ROOT=Path(__file__).resolve().parent
def terminal():
    # Never bootstrap a stopped terminal from the scanner.
    tasks=subprocess.check_output(['tasklist.exe','/FI','IMAGENAME eq terminal64.exe','/NH'],creationflags=0x08000000)
    if b'terminal64.exe' not in tasks.lower(): raise RuntimeError('Open MT5 demo first')
    if not mt.initialize(r'C:\Program Files\MetaTrader 5\terminal64.exe',timeout=8000): raise RuntimeError('MT5 unavailable')
def check():
    a=mt.account_info()
    if not a or a.trade_mode!=mt.ACCOUNT_TRADE_MODE_DEMO or a.currency!='USD' or not mt.terminal_info().connected:
        raise RuntimeError('Connected USD demo required')
def load(sym,n):
    info=mt.symbol_info(sym)
    if not info or info.trade_contract_size!=1 or info.currency_profit!='USD' or info.trade_tick_size!=info.point:
        raise ValueError('Unsupported contract '+sym)
    b=mt.copy_rates_from_pos(sym,mt.TIMEFRAME_M1,0,n)
    if b is None or len(b)<1600 or np.any(np.diff(b['time'])<=0): raise RuntimeError('Missing M1 '+sym)
    spec=(info.volume_step,info.volume_min,max(info.trade_stops_level,info.trade_freeze_level)*info.point,info.spread*info.point,info.point)
    return b,spec

def report(folder):
    rows=[]
    events=calls(folder/'result.json')
    for sym,d in SYMS.items():
        check()
        b,spec=load(sym,90000)
        print(sym,local(b['time'][0]),local(b['time'][-1]),spec,flush=True)
        def add(source,t,i,direction,basis):
            row=dict(source=source,signal=local(t),symbol=sym,direction='BUY' if direction==1 else 'SELL',basis=basis)
            if i>=len(b) or b['time'][i]-t>60 or i<5: row['status']='missing quotes'
            elif basis.startswith('edited'): row['status']='edited'
            else:
                row['first_quote']=local(b['time'][i])
                row.update(score(b,i,direction,spec))
            rows.append(row)
        for t,i in signals(b,d).items(): add('V4',t,i,d,'closed bars')
        for t,name,side,basis in events:
            if name==sym: add('Telegram',t,int(np.searchsorted(b['time'],t,side='right')),side,basis)
    for t,name,side,basis in events:
        if name not in SYMS: rows.append(dict(source='Telegram',signal=local(t),symbol=name,direction='BUY' if side==1 else 'SELL',basis=basis,status='unsupported'))
    rows.sort(key=lambda x:x['signal'])
    for src in ('Telegram','V4'):
        until=0
        daily={}
        for row in rows:
            if row['source']!=src or row['status']!='scored':continue
            if stamp(row['first_quote'])<until: row['status']='overlap'
            elif daily.get(row['first_quote'][:10],0)-row['risk'] < -10:
                row['status']='daily limit'
            else:
                until=stamp(row['end'])
                day=row['end'][:10]
                daily[day]=daily.get(day,0)+row['pnl']
    save(folder/'comparison.csv',FIELDS,rows)
    tg=[x for x in rows if x['source']=='Telegram']
    save(folder/'telegram.csv',FIELDS,tg)
    summary=[]
    last=local(time.time())[:10]
    for days in (56,28,7,1):
        start=local(stamp(last)-days*86400)[:10]
        for sym in list(SYMS)+['All']:
            selected=[x for x in rows if x['source']=='V4' and start<=x['signal']<last and (sym=='All' or x['symbol']==sym)]
            pnl=[x['pnl'] for x in selected if x['status']=='scored']
            summary.append(dict(start=start,symbol=sym,signals=len(selected),trades=len(pnl),wins=sum(x>0 for x in pnl),
                                net=round(sum(pnl),2),worst=min(pnl,default=0),over_budget=sum(x['status']=='over budget' for x in selected)))
    save(folder/'summary.csv','start symbol signals trades wins net worst over_budget',summary)

def watch(folder):
    # Keep raw observations independent from any open MT5 positions.
    path=folder/'signals.csv'
    seen=set()
    if path.exists():
        with path.open() as f: seen.update((x['signal'],x['symbol']) for x in csv.DictReader(f))
    while not (folder/'stop.flag').exists():
        try:
            check()
            now=time.time()
            lines=[]
            for sym,d in SYMS.items():
                b,spec=load(sym,3000)
                tick=mt.symbol_info_tick(sym)
                t=int(b['time'][-1])
                status='Waiting for confirmation'
                if not tick or not 0<=now-tick.time<=20 or not 0<=now-t<60 or tick.ask<tick.bid:
                    status='Stale quote'
                elif t in signals(b,d):
                    e,sl,tp,r=plan(b,len(b)-1,d,spec,(tick.bid,tick.ask))
                    key=(local(t),sym)
                    side='BUY' if d==1 else 'SELL'
                    status='Over budget' if r>2 else 'Paper '+side
                    if now-t>15: status='Expired'
                    if key not in seen and status!='Expired':
                        with path.open('a',newline='') as f:
                            writer=csv.writer(f)
                            if f.tell()==0:writer.writerow('signal,symbol,side,entry,stop,target,lots,risk,status'.split(','))
                            writer.writerow([*key,side,e,sl,tp,spec[1],r,status])
                        seen.add(key)

                    status+=f' | {spec[1]} lots | {e:.3f} | SL {sl:.3f} | TP {tp:.3f} | risk {r:.2f}'
                lines.append(f'<p><b>{sym}</b> &nbsp; {status}</p>')
            body=''.join(lines)
        except Exception as exc:
            body='Paused. '+html.escape(str(exc))
        page=folder/'monitor.html'
        tmp=page.with_suffix('.tmp')
        tmp.write_text('<meta charset="utf-8"><meta http-equiv="refresh" content="5"><title>V4 Spike Watch</title><style>body{background:#102334;color:#edf9ff;font:18px Segoe UI;margin:6%}p{padding:18px;background:#17344a}b{color:#70e5bc}</style><h1>V4 Spike Watch</h1>Research only · No orders · Zimbabwe '+local(time.time())+time.strftime(':%S')+body+'Ignore stale pages. Paper setups are unvalidated. No link to Telegram.',encoding='utf8')
        tmp.replace(page)
        time.sleep(5)
    (folder/'stop.flag').unlink(missing_ok=True)
    (folder/'monitor.html').write_text('<h1>V4 Spike Watch stopped</h1>')

if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('--watch',action='store_true')
    p.add_argument('--folder',type=Path,default=Path(os.environ['LOCALAPPDATA'])/'V4SpikeWatch')
    a=p.parse_args()
    a.folder.mkdir(exist_ok=True,parents=True)
    terminal()
    try:
        check()
        if a.watch: watch(a.folder)
        else: report(a.folder)
    finally: mt.shutdown()
