import datetime as dt, MetaTrader5 as mt
def stamp(s): return int(dt.datetime.fromisoformat(s).replace(tzinfo=dt.timezone.utc).timestamp())
def fmt(t): return dt.datetime.fromtimestamp(t,tz=dt.timezone.utc).isoformat()
if not mt.initialize(r'C:\Program Files\MetaTrader 5\terminal64.exe',timeout=8000): raise SystemExit(str(mt.last_error()))
a=mt.account_info()
if not a or a.trade_mode!=mt.ACCOUNT_TRADE_MODE_DEMO or not mt.terminal_info().connected: raise SystemExit('No demo connection')


import json,sys
try:
 for s in ("Range Break 100 Index","Range Break 200 Index"):
    i=mt.symbol_info(s)
    data=dict(symbol=s,point=i.point,contract=i.trade_contract_size,minimum=i.volume_min,step=i.volume_step,maximum=i.volume_max,tick=i.trade_tick_size,stopPoints=max(i.trade_stops_level,i.trade_freeze_level),floorSpread=i.spread)
    for tf,k in ([(5,'m5')] if '--five' in sys.argv else [(15,'m15'),(mt.TIMEFRAME_H1,'h1')]):
        bars=mt.copy_rates_range(s,tf,stamp('2026-06-25' if k=='m5' else '2025-10-01'),stamp('2026-12-28')-1)
        if bars is None or len(bars)<1000: raise RuntimeError(str(mt.last_error()))
        print(s,k,len(bars),fmt(bars[0]['time']),fmt(bars[-1]['time']),bars[-1],file=sys.stderr)
        data[k]=[[int(b['time']),float(b['open']),float(b['high']),float(b['low']),float(b['close']),int(b['spread'])] for b in bars]
    print(json.dumps(data,separators=(',',':')))
finally:
 mt.shutdown()
