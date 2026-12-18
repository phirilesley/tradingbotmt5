// Indicative, single-symbol OHLC replay. Run the MT5 tester separately.
// No order APIs, no credentials, no exchange of account or trade data.
import { createInterface } from 'node:readline';
import { strict as assert } from 'node:assert';
import { api, signal } from './rules.mjs';

function series(rows) {
  let fast, slow, trend;
  return rows.map(([time,open,high,low,close,spread]) => {
    assert.ok(low>0 && low<=Math.min(open,close) && high>=Math.max(open,close) && spread>=0);
    fast = (fast ?? close) + 2/21*(close-(fast ?? close));
    slow = (slow ?? close) + 2/51*(close-(slow ?? close));
    trend = (trend ?? close) + 2/201*(close-(trend ?? close));
    return {time,open,high,low,close,spread,fast,slow,trend};
  });
}

// Only closed bars are visible when generating entries. SL takes priority
// when both exit prices are touched. Stop changes take effect on the next bar.
function replay(info,bot,start,end,multiplier) {
  const {point,contract,minimum,maximum,step,tick,symbol} = info;
  const hourly = bot===2 || !info.m15;
  const candles = hourly ? info.h1 : info.m15;
  const higher = hourly ? info.h4 : info.h1;
  const seconds = hourly ? 14400 : 3600;
  const synthetic=symbol.endsWith(' Index');
  const minSpread = synthetic ? 1 : symbol.startsWith('EURUSD') ? 11 : 18;
  const adjust = (p,up) => (up ? Math.ceil(p/tick) : Math.floor(p/tick))*tick;
  // In the fee sensitivity run the EA still sizes with its USD 10 reserve.
  const cost = process.argv.includes('--no-fee') ? 0 : 10*multiplier;
  const slip = 2*point*multiplier;
  let balance=10000,peak=balance,dayStart=balance,halt=0,day=-1,drawdown=0;
  let trades=0,wins=0,grossWin=0,grossLoss=0,skipped=0,pos=null,h=0;
  const losses=[];
  const from=Date.parse(start+'T00:00:00Z')/1000, to=Date.parse(end+'T00:00:00Z')/1000;
  const sample=candles.filter(b=>b.time>=from && b.time<to);
  assert.ok(sample.length>1000 && sample[0].time-from<5*86400 && to-sample.at(-1).time<5*86400);
  function exit(mark,time) {
    const pnl=((mark-pos.entry)*pos.dir*contract-cost)*pos.lots;
    balance+=pnl;
    trades++;
    if (pnl>0) { wins++; grossWin+=pnl; losses.length=0; }
    else { grossLoss-=pnl; losses.push(time); }
    pos=null;
  }
  for(let i=52;i<candles.length;i++) {
    const c=candles[i], t=c.time;
    if(t<from || t>=to) continue;
    while(h+1<higher.length && higher[h+1].time+seconds<=t) h++;
    assert.ok(h>=200 && higher[h].time+seconds<=t && t-higher[h].time<5*86400);
    const trend=Math.sign(higher[h].close-higher[h].trend);
    const history=candles.slice(i-52,i).reverse();
    const ref=history[0], atr=api.PriorATR(history);
    const spread=Math.max(minSpread,ref.spread)*point*multiplier;
    const date=new Date(t*1000), hour=date.getUTCHours();
    const mark=pos && pos.dir<0 ? c.open+spread : c.open;
    const equity=balance+(pos ? (mark-pos.entry)*pos.dir*contract*pos.lots : 0);
    const today=Math.floor(t/86400);
    if(today!==day) dayStart=equity;
    peak=Math.max(peak,equity);
    drawdown=Math.max(drawdown,1-equity/peak);
    halt=api.HaltLevel(equity,dayStart,peak,halt,today!==day);
    day=today;
    if(halt && pos) exit(mark-pos.dir*slip,t);
    if(!pos && !halt && (synthetic || (hour>=7 && hour<21 && date.getUTCDay()%6!==0)) &&
       (!losses.length || t-losses.at(-1)>=1800) && (losses.length<3 || t-losses.at(-3)>7200)) {
      const rule=signal(history,bot,trend,ref.fast,ref.slow);
      const dir=Math.sign(rule);
      const biasOK=!synthetic || dir===(symbol.startsWith('Boom') ? 1 : -1);
      if(dir && biasOK && spread<=atr*.12 && Math.abs(c.open-ref.close)<=atr*.4) {
        const quoted=dir>0 ? c.open+spread : c.open;
        const stop=adjust(quoted-dir*2*atr,dir<0);
        const target=adjust(quoted+dir*2*Math.abs(quoted-stop),dir>0);
        const perLot=(Math.abs(quoted-stop)+20*point)*contract+10*multiplier;
        const lots=api.RoundLots(api.RemainingBudget(equity,dayStart,peak,0,.10),perLot,minimum,maximum,step);
        const minDistance=info.stopPoints*point+tick;
        if(lots>0 && (quoted-stop)*dir-spread>=minDistance) pos={dir,lots,entry:quoted+dir*slip,stop,target};
        else skipped++;
      }
    }
    if(!pos) continue;
    const {dir,entry,stop,target}=pos;
    const offset=dir<0 ? spread : 0;
    const adverse=(dir>0 ? c.low : c.high)+offset;
    const best=(dir>0 ? c.high : c.low)+offset;
    const close=c.close+offset;
    if(dir*(adverse-stop)<=0) exit((dir>0 ? Math.min(c.open,stop) : Math.max(c.open+offset,stop))-dir*slip,t);
    else if(dir*(best-target)>=0) exit(target,t);
    else if(t===sample.at(-1).time) exit(close-dir*slip,t);
    else {
      const next=adjust(api.ImprovedStop(dir,entry,close,stop,Math.abs(target-entry)/2,atr),dir<0);
      if((close-next)*dir>=info.stopPoints*point+tick && (next-stop)*dir>=tick*.5) pos.stop=next;
    }
    drawdown=Math.max(drawdown,1-balance/peak);
  }
  const f=x=>Number(x.toFixed(2));
  return {symbol,bot,tf:hourly?'H1':'M15',start,end,multiplier,cost,trades,wins,net:f(balance-10000),
    sampledDDpct:f(drawdown*100),factor:grossLoss ? f(grossWin/grossLoss) : null,skipped};
}
let count=0;
for await (const line of createInterface({ input:process.stdin })) {
  const info=JSON.parse(line);
  for(const name of ['h4','h1','m15']) if(info[name]) info[name]=series(info[name]);
  for(const bot of info.symbol.endsWith(' Index') ? [1] : [1,2,3])
    for(const [start,end] of [['2024-07-01','2025-01-01'],['2025-01-01','2025-10-01'],
                              ['2025-10-01','2026-12-18']])
      if(!info.symbol.endsWith('micro') || start==='2025-10-01')
        for(const multiplier of [1,2]) console.log(JSON.stringify(replay(info,bot,start,end,multiplier)));
  count++;
}
assert.equal(count,2,'Incomplete feed. Discard partial run.');
