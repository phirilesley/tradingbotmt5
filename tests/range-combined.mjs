// Run with the M15 and M5 JSONL exports. One shared position, M5 execution.
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
import {api} from './daily.mjs';
const read=file=>readFileSync(file,'utf8').trim().split(/\r?\n/).map(x=>JSON.parse(x));
const stamp=d=>Date.parse(d)/1000;
const end=stamp('2026-12-28');
const market={};
for(const row of process.argv.slice(2).flatMap(read)){
  const id=row.symbol.split(' ')[2];
  assert(row.point===.1 && row.tick===.1 && row.contract===1 && row.minimum===.01 && row.step===.01);
  const data=market[id]??={};
  for(const tf of [5,15]){
    const rows=row['m'+tf];
    if(!rows)continue;
    const bars=rows.map(([t,open,high,low,close,s])=>({t,open,high,low,close,s}));
    assert(bars[0].t<=stamp('2026-06-26') && bars.at(-1).t===end-tf*60);
    const map=data[tf]=new Map();
    for(let i=1;i<bars.length;i++){
      const b=bars[i],prev=bars[i-1];
      assert(b.t>prev.t && b.t-prev.t<=1800);
      b.spread=Math.max(20,row.floorSpread,prev.s)*row.point;
      b.min=row.stopPoints*row.point+row.tick;
      map.set(b.t,b);
      if(i<52 || b.t-bars[i-52].t!==52*tf*60)continue;
      const h=bars.slice(i-52,i).reverse(),atr=api.PriorATR(h);
      b.rules={};
      for(const mode of [5,7,8,9]){
        const dir=mode===5?api.RangeSignal(h,atr,5):api.ExtraRange(h,atr,mode);
        if(dir)b.rules[mode]={dir,atr,ref:prev};
      }
    }
  }
}
const grid=(x,d)=>(d>0?Math.ceil(x*10):Math.floor(x*10))/10;
function run(ids,frames,mode,start,fee){
  let bal=10000,peak=bal,base=bal,halt=0,pos,trades=0,wins=0,losses=[],daily=new Map();
  const routes=mode===10?[7,8,9]:[mode];
  for(let t=stamp(start);t<end;t+=300){
    let c=pos && market[pos.id][5].get(t);
    if(pos && !c)continue;
    const offset=pos?.d<0?c.spread:0;
    const eq=bal+(pos?(c.open+offset-pos.entry)*pos.d*pos.lots:0);
    if(t%86400===0)base=eq;
    peak=Math.max(peak,eq);
    halt=api.HaltLevel(eq,base,peak,halt,t%86400===0);
    if(!pos && !halt && (!losses.length || t-losses.at(-1)>=1800) && (losses.length<3 || t-losses.at(-3)>7200)){
      search:for(const id of ids)for(const tf of frames){
        const b=market[id][tf].get(t);
        c=market[id][5].get(t);
        if(!b?.rules || !c)continue;
        const rule=routes.map(r=>b.rules[r]).find(Boolean);
        if(!rule)continue;
        const {dir:d,atr,ref}=rule;
        if(c.spread>atr*.12 || Math.abs(c.open-ref.close)>.4*atr)continue;
        const q=c.open+(d>0?c.spread:0);
        const sl=grid((d>0?ref.low:ref.high)-d*.15*atr,-d);
        if((q-sl)*d-c.spread<c.min)continue;
        const risk=Math.abs(q-sl)+2;
        const lots=api.RoundLots(api.RemainingBudget(eq,base,peak,0,.1),risk+10,.01,10,.01);
        if(!lots)continue;
        pos={d,id,lots,entry:q+d*.2,sl,tp:grid(q+d*api.RangeGross(risk,10,2),d)};
        break search;
      }
    }
    if(!pos)continue;
    const {d,entry,sl,tp,lots}=pos;
    const off=d<0?c.spread:0,close=c.close+off;
    let exit;
    if(halt)exit=c.open+off-d*.2;
    else if(d*((d>0?c.low:c.high)+off-sl)<=0)exit=(d>0?Math.min(c.open,sl):Math.max(c.open+off,sl))-d*.2;
    else if(d*((d>0?c.high:c.low)+off-tp)>=0)exit=tp;
    else if(t===end-300)exit=close-d*.2;
    else {
      const next=grid(api.DollarStop(d,entry,close,sl,lots),-d);
      if((tp-close)*d>=c.min && (close-next)*d>=c.min && (next-sl)*d>.05)pos.sl=next;
      continue;
    }
    const pnl=((exit-entry)*d-fee)*lots,day=Math.floor(t/86400);
    bal+=pnl;trades++;pos=null;
    daily.set(day,(daily.get(day)??0)+pnl);
    if(pnl>0){wins++;losses=[];}else losses.push(t);
  }
  const days=[...daily.values()];
  console.log([ids.join('+'),frames.join('+'),mode,start,fee,trades,wins,(bal-10000).toFixed(2),Math.min(0,...days).toFixed(2),days.filter(x=>x<0).length,days.filter(x=>x>=10).length].join(','));
}
console.log('market,tf,mode,start,fee,trades,wins,net,worst,red,hit');
for(const ids of [[200],[100],[200,100]])for(const frames of [[15],[5],[15,5]])
for(const mode of [5,7,8,9,10])for(const fee of [10,0])
for(const start of ['2026-06-28','2026-09-28','2026-11-28','2026-12-21','2026-12-27'])run(ids,frames,mode,start,fee);
