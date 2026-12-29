from scanner import terminal,check,load,SYMS,mt,np
import json
terminal()
try:
    check()
    for s,d in SYMS.items():
        b,spec=load(s,90000)
        print(json.dumps([s,d,spec,[[int(x['time']),x['open'],x['high'],x['low'],x['close'],int(x['spread'])] for x in b]],separators=(',',':')))
finally:
    mt.shutdown()

