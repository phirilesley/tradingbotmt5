// Indicative, single-symbol OHLC replay. Run the MT5 tester separately.
// No order APIs, no credentials, no exchange of account or trade data.
import { createInterface } from 'node:readline';
import { strict as assert } from 'node:assert';
import { api, signal } from './daily.mjs';

function series(rows) {
  let fast,slow,trend,gain=0,loss=0,prev;
  return rows.map(([time,open,high,low,close,spread]) => {
    assert.ok(low>0 && low<=Math.min(open,close) && high>=Math.max(open,close) && spread>=0);
    fast = (fast ?? close) + 2/21*(close-(fast ?? close));
    slow = (slow ?? close) + 2/51*(close-(slow ?? close));
    trend = (trend ?? close) + 2/201*(close-(trend ?? close));
    const change=close-(prev??close);
    gain=(13*gain+Math.max(0,change))/14;
    loss=(13*loss+Math.max(0,-change))/14;
    prev=close;
    const rsi=gain+loss ? 100*gain/(gain+loss) : 50;
    return {rsi,time,open,high,low,close,spread,fast,slow,trend};
  });
}

// Only closed bars are visible when generating entries. SL takes priority
// when both exit prices are touched. Stop changes take effect on the next bar.
// Research only. Require a prior filtered break followed by a closed retest.
export function retest(b,side,hourly,quarter,atr) {
  const prior=b.slice(1);
  const old=api.PriorATR(prior);
  const setup=api.IndexEntry(prior,side,hourly,quarter,old);
  if(api.FilterIndex(prior,side,setup,old,7,true)!==7) return 0;
  const six=b.slice(2,8);
  const level=side>0 ? Math.max(...six.map(c=>c.high)) : Math.min(...six.map(c=>c.low));
  const edge=side>0?b[0].low:b[0].high;
  const touch=side*(edge-level);
  return touch>=-.2*atr && touch<=.2*atr && side*(b[0].close-level)>.1*atr &&
    side*(b[0].close-b[0].open)>0 && b[0].high-b[0].low<=2*atr ? 8 : 0;
}

function replay(info,bot,start,end,multiplier,frame=null,early=false,route=0,filters=false,goal=4) {
  const stats={};
  const reasons={};
  const {point,contract,minimum,maximum,step,tick,symbol} = info;
  const hourly = bot===2 || bot===4.5;
  let quarter=0;
  const candles = frame ? info[frame] : hourly ? info.h1 : info.m15;
  const higher = hourly ? info.h4 : info.h1;
  const seconds = hourly ? 14400 : 3600;
  const synthetic=symbol.endsWith(' Index');
  const range=bot===15 || bot===16;
  const threeR=range && !process.argv.includes('--legacy-fixed');
  const minSpread = frame || range ? info.floorSpread : synthetic ? 1 : symbol.startsWith('EURUSD') ? 11 : 18;
  const adjust = (p,up) => (up ? Math.ceil(p/tick) : Math.floor(p/tick))*tick;
  // In the fee sensitivity run the EA still sizes with its USD 10 reserve.
  const reserve=multiplier===3 ? 0 : 10;
  const cost = multiplier===2 ? 10 : 0;
  const slip = 2*point;
  let balance=10000,peak=balance,dayStart=balance,halt=0,day=-1,drawdown=0;
  let trades=0,wins=0,grossWin=0,grossLoss=0,skipped=0,pos=null,h=0;
  const losses=[], daily=new Map();
  const from=Date.parse(start+'T00:00:00Z')/1000, to=Date.parse(end+'T00:00:00Z')/1000;
  const sample=candles.filter(b=>b.time>=from && b.time<to);
  if(frame || range){
    const step=range?900:frame==='m1'?60:300;
    assert.ok(sample.length>=0.98*(to-from)/step && sample[0].time-from<=step && to-sample.at(-1).time<=step);
  } else assert.ok(sample.length>1000 && sample[0].time-from<5*86400 && to-sample.at(-1).time<5*86400);
  function exit(mark,time) {
    const pnl=((mark-pos.entry)*pos.dir*contract-cost)*pos.lots;
    const d=Math.floor(time/86400); daily.set(d,(daily.get(d)||0)+pnl); balance+=pnl;
    if(frame){
      const group=stats[pos.state]??={count:0,losses:0,net:0};
      group.count++;
      group.losses+=Number(pnl<0);
      group.net+=pnl;
    }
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
    const spread=Math.max(minSpread,ref.spread)*point;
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
    if(!pos && !halt && (!frame || t-history[51].time===52*(frame==="m1"?60:300)) && (synthetic || (hour>=7 && hour<21 && date.getUTCDay()%6!==0)) &&
       (!losses.length || t-losses.at(-1)>=1800) && (losses.length<3 || t-losses.at(-3)>7200)) {
      let rule;
      if(frame){
        while(quarter+1<info.m15.length && info.m15[quarter+1].time+900<=t) quarter++;
        const q=info.m15[quarter];
        const side=symbol.startsWith('Boom')?1:-1;
        assert.ok(quarter>=50 && q.time+900<=t && t-q.time<1800 && t-higher[h].time<7200);
        const raw=api.IndexEntry(history,side,trend,Math.sign(q.close-q.slow),atr);
        const code=route===8 ? retest(history,side,trend,Math.sign(q.close-q.slow),atr) : api.FilterIndex(history,side,raw,atr,route,filters);
        if(raw>0 && code<0) reasons[code]=(reasons[code]??0)+1;
        rule=code>0?side:0;
      } else if(range) rule=api.RangeSignal(history,atr,bot-10);
      else if(bot>=5) {
        const bias=synthetic?(symbol.startsWith('Boom')?1:-1):0;
        rule=bot===9 ? (api.SmallMove(history,trend,ref.fast,ref.slow,atr)>0?trend:0) : api.Candidate(history,bias,trend,ref.fast,ref.slow,atr,bot-5)>0?trend:0;
      } else if(bot>=4){
        const old=history[1];
        rule=trend*(old.fast-old.slow)<=0 && trend*(ref.fast-ref.slow)>0 &&
          trend*(ref.rsi-50)>=2 && trend*(ref.rsi-50)<=20 ? trend : 0;
      } else rule=signal(history,bot,trend,ref.fast,ref.slow);
      const dir=Math.sign(rule);
      const biasOK=range || !synthetic || dir===(symbol.startsWith('Boom') ? 1 : -1);
      if(dir && biasOK && spread<=atr*(frame ? 0.25 : 0.12) && Math.abs(c.open-ref.close)<=atr*.4) {
        const quoted=dir>0 ? c.open+spread : c.open;
        const stop=adjust(range?(dir>0?ref.low:ref.high)-dir*.15*atr:quoted-dir*2*atr,dir<0);
        
        const perLot=(Math.abs(quoted-stop)+20*point)*contract+reserve;
        const lots=api.RoundLots(api.RemainingBudget(equity,dayStart,peak,0,.10),perLot,minimum,maximum,step);
        const target=lots>0 ? adjust(quoted+dir*(threeR?api.RangeGross(perLot-reserve,reserve,20*point*contract)/contract:(frame?goal:5)/(lots*contract)),dir>0) : 0;
        const minDistance=info.stopPoints*point+tick;
        if(lots>0 && dir*(target-quoted)+spread>=minDistance && (quoted-stop)*dir-spread>=minDistance) pos={state:frame?api.MarketState(history,atr):0,dir,lots,entry:quoted+dir*slip,stop,target};
        else skipped++;
      }
    }
    if(!pos) continue;
    const {dir,entry,stop,target,lots}=pos;
    const offset=dir<0 ? spread : 0;
    const adverse=(dir>0 ? c.low : c.high)+offset;
    const best=(dir>0 ? c.high : c.low)+offset;
    const close=c.close+offset;
    if(dir*(adverse-stop)<=0) exit((dir>0 ? Math.min(c.open,stop) : Math.max(c.open+offset,stop))-dir*slip,t);
    else if(dir*(best-target)>=0) exit(target,t);
    else if(t===sample.at(-1).time) exit(close-dir*slip,t);
    else {
      const next=adjust((early?api.IndexStop:api.DollarStop)(dir,entry,close,stop,lots*contract),dir<0);
      if((target-close)*dir>=info.stopPoints*point+tick && (close-next)*dir>=info.stopPoints*point+tick && (next-stop)*dir>=tick*.5) pos.stop=next;
    }
    drawdown=Math.max(drawdown,1-balance/peak);
  }
  const f=x=>Number(x.toFixed(2));
  return {route,filters,goal:threeR?'3R':frame?goal:5,stats,reasons,reserve,best:f(Math.max(0,...daily.values())),worst:f(Math.min(0,...daily.values())),days:(to-from)/86400,hit:[...daily.values()].filter(x=>x>=10).length,red:[...daily.values()].filter(x=>x<0).length,quiet:(to-from)/86400-daily.size,symbol,bot,early,tf:frame??(hourly?'H1':'M15'),start,end,multiplier,cost,trades,wins,net:f(balance-10000),
    sampledDDpct:f(drawdown*100),factor:grossLoss ? f(grossWin/grossLoss) : null,skipped};
}
let count=0;
for await (const line of createInterface({ input:process.stdin })) {
  const info=JSON.parse(line);
  for(const name of ['h4','h1','m15','m5','m1']) if(info[name]) info[name]=series(info[name]);
  if(info.symbol.startsWith('Range Break')){
    for(const [series,step] of [[info.m15,900],[info.h1,3600]])
      for(let i=1;i<series.length;i++) assert.equal(series[i].time-series[i-1].time,step);
    for(const bot of [15,16]) for(const multiplier of [1,2]){
      for(const [start,end] of [['2026-01-01','2026-09-28'],...['2026-06-28','2026-09-28','2026-11-28','2026-12-21','2026-12-27'].map(x=>[x,'2026-12-28'])]){
        const r=replay(info,bot,start,end,multiplier);
        delete r.stats; delete r.reasons;
        console.log(JSON.stringify(r));
      }
    }
    count++;
    continue;
  }
  if(process.argv.includes('--windows')){
    for(const frame of ['m5','m1']){
      const data=info[frame],step=frame==='m1'?60:300;
      for(let i=1;i<data.length;i++) assert.ok(data[i].time>data[i-1].time && data[i].time-data[i-1].time<=7200);
      for(const start of ['2026-06-20','2026-09-20','2026-11-20','2026-12-13','2026-12-19']){
        const from=Date.parse(start+'T00:00:00Z')/1000;
        if(data.length<53 || data[52].time>from){
          console.error(info.symbol,frame,start,'unavailable');
          continue;
        }
        for(const [route,filters] of [[0,false],[7,true],[7,false],[6,true],[8,true]]){
          const r=replay(info,10,start,'2026-12-20',3,frame,true,route,filters,4);
          r.spreadFloor=info.floorSpread;
          r.pass=r.net>0 && r.trades>0;
          r.status=!r.trades?'no trades':r.pass?'positive':'nonpositive';
          delete r.stats;
          delete r.reasons;
          console.log(JSON.stringify(r));
        }
      }
    }
    count++;
    continue;
  }
  if(info.m1){
    for(const frame of ['m1','m5']){
      for(const [i,c] of info[frame].entries()) if(i) assert.ok(c.time>info[frame][i-1].time && c.time-info[frame][i-1].time<=7200);
      if(process.argv.includes('--accuracy')){
        for(const [start,end] of [['2026-11-02','2026-11-11'],['2026-11-11','2026-11-19'],['2026-11-19','2026-12-19']])
          for(const route of [0,6,7]) for(const filters of [false,true]) for(const goal of [3,4])
            console.log(JSON.stringify(replay(info,10,start,end,3,frame,true,route,filters,goal)));
        continue;
      }
      for(const multiplier of [1,3]) for(const early of [false,true])
        console.log(JSON.stringify(replay(info,10,'2026-11-19','2026-12-19',multiplier,frame,early)));
    }
    count++;
    continue;
  }
  for(const bot of info.symbol.endsWith(' Index') ? [1,5,9] : [1,2,3,4,4.5,5,9])
    for(const [start,end] of [['2025-01-01','2026-01-01'],['2026-01-01','2026-12-18']])
      if(!info.symbol.endsWith("micro") || start==="2026-01-01") for(const multiplier of [1,2,3]) console.log(JSON.stringify(replay(info,bot,start,end,multiplier)));
  count++;
}
assert.equal(count,2);

