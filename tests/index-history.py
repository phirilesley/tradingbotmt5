import datetime as dt, MetaTrader5 as mt
def stamp(s): return int(dt.datetime.fromisoformat(s).replace(tzinfo=dt.timezone.utc).timestamp())
def fmt(t): return dt.datetime.fromtimestamp(t,tz=dt.timezone.utc).isoformat()
if not mt.initialize(r'C:\Program Files\MetaTrader 5\terminal64.exe',timeout=8000): raise SystemExit(str(mt.last_error()))
a=mt.account_info()
if not a or a.trade_mode!=mt.ACCOUNT_TRADE_MODE_DEMO or not mt.terminal_info().connected: raise SystemExit('No demo connection')

import json, sys
windows="--windows" in sys.argv
try:
 for s in ('Boom 500 Index','Crash 500 Index'):
    i=mt.symbol_info(s)
    data=dict(symbol=s,point=i.point,contract=i.trade_contract_size,minimum=i.volume_min,step=i.volume_step,maximum=i.volume_max,tick=i.trade_tick_size,stopPoints=max(i.trade_stops_level,i.trade_freeze_level),floorSpread=i.spread)
    for tf,k in [(1,'m1'),(5,'m5'),(15,'m15'),(mt.TIMEFRAME_H1,'h1')]:
        if windows:
            start='2026-10-25' if tf==1 and mt.terminal_info().maxbars<280000 else '2026-06-10' if tf<15 else '2026-05-01'
            bars=mt.copy_rates_range(s,tf,stamp(start),stamp('2026-12-20')-1)
            print(s,k,len(bars) if bars is not None else mt.last_error(),file=sys.stderr,flush=True)
        else:
            bars=mt.copy_rates_range(s,tf,stamp('2026-11-01' if tf<15 else '2026-09-01'),stamp('2026-12-19')-1)
        if bars is None or len(bars)<1000: raise RuntimeError(str(mt.last_error()))
        data[k]=[[int(b['time']),float(b['open']),float(b['high']),float(b['low']),float(b['close']),int(b['spread'])] for b in bars]
    print(json.dumps(data,separators=(',',':')))
finally:
 mt.shutdown()
