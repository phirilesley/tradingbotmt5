"""Read historical quotes only. Pipe JSON to replay.mjs. No orders or account identifiers."""
import datetime as dt
import json
import sys
import MetaTrader5 as mt

def stamp(date):
    return int(dt.datetime.fromisoformat(date).replace(tzinfo=dt.timezone.utc).timestamp())

def read_bars(symbol, timeframe):
    result = []
    dates = ["2024-01-01", "2024-07-01", "2025-01-01", "2025-07-01", "2025-10-01",
             "2026-01-01", "2026-07-01", "2026-12-18"]
    if symbol.endswith(' Index'):
        dates[0] = "2024-05-01"  # 24-hour candles must fit the terminal's 100k bar window
    if symbol.endswith('micro'):
        dates = dates[3:]  # gold micro availability begins in June 2025
    for start, end in zip(dates, dates[1:]):
        raw = mt.copy_rates_range(symbol, timeframe, stamp(start), stamp(end)-1)
        if raw is None or not len(raw):
            raise RuntimeError(f"Missing {symbol} {timeframe} from {start} ({mt.last_error()[0]})")
        result.extend([int(b['time']),float(b['open']),float(b['high']),float(b['low']),
                       float(b['close']),int(b['spread'])] for b in raw)
    gaps = [b[0]-a[0] for a,b in zip(result,result[1:])]
    if (min(gaps)<=0 or max(gaps)>(7200 if symbol.endswith(' Index') else 5*86400)
            or result[0][0]>stamp(dates[0])+5*86400
            or result[-1][0]<stamp(dates[-1])-5*86400):
        raise RuntimeError(f"Incomplete {symbol} history. Bounds {result[0][0]} to {result[-1][0]}, max gap {max(gaps)} seconds")
    return result

if not mt.initialize(r"C:\Program Files\MetaTrader 5\terminal64.exe",timeout=10000):
    sys.exit("Open the connected MT5 demo first.")
try:
    account = mt.account_info()
    if not account or account.trade_mode != mt.ACCOUNT_TRADE_MODE_DEMO or account.currency!='USD':
        sys.exit("This test requires a connected demo.")
    synthetic = '--synthetics' in sys.argv
    names = ["Boom 500 Index", "Crash 500 Index"] if synthetic else ["EURUSD", "XAUUSD"]
    if '--micro' in sys.argv:
        names = ["EURUSDmicro", "XAUUSDmicro"]
    for symbol in names:
        info = mt.symbol_info(symbol)
        if not info:
            sys.exit(f"{symbol} is unavailable")
        data = dict(symbol=symbol,point=info.point,contract=info.trade_contract_size,
                    minimum=info.volume_min,step=info.volume_step,maximum=info.volume_max,
                    tick=info.trade_tick_size,stopPoints=max(info.trade_stops_level,info.trade_freeze_level))
        frames = [('h1',mt.TIMEFRAME_H1)]
        if not synthetic:
            frames.append(('h4',mt.TIMEFRAME_H4))
        if synthetic or '--hourly' not in sys.argv:
            frames.append(('m15',mt.TIMEFRAME_M15))
        for name,tf in frames:
            data[name] = read_bars(symbol,tf)
            print(symbol, name, len(data[name]), file=sys.stderr, flush=True)
        print(json.dumps(data,separators=(',',':')),flush=True)
finally:
    mt.shutdown()
