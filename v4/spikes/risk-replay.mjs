import fs from 'node:fs';
import {api} from '../../tests/daily.mjs';
const src=fs.readFileSync(new URL('../SpikeEntry.mqh',import.meta.url),'utf8');
const decide=Function('MathMax','MathMin','MathAbs','return function(b,m,h,daily,side,variant)'+src.slice(src.indexOf('{')).replace(/\b(?:int|double)\s+/g,'let '))(Math.max,Math.min,Math.abs);
console.log('symbol,variant,start,end,plan,slots,daily,target,status,trades,wins,net,worstDay,drawdown,adds,maxOpen,peakStop');
for(const line of fs.readFileSync(process.argv[2],'utf8').trim().split(/\r?\n/)){
 const [sym,d,[step,minimum,min,floor,p],raw]=JSON.parse(line);
 const bars=raw.map(([t,open,high,low,close,s])=>({t,open,high,low,close,s}));
 const groups=n=>{
  const map=new Map();
  for(let i=0;i+n<=bars.length;i++){
   const t=bars[i].t;
   if(t%(60*n)||bars[i+n-1].t!==t+(n-1)*60)continue;
   const a=bars.slice(i,i+n);
   map.set(t,{open:a[0].open,close:a.at(-1).close,low:Math.min(...a.map(b=>b.low)),high:Math.max(...a.map(b=>b.high))});
  }
  return (t,k)=>Array.from({length:k},(_,j)=>map.get(t-t%(60*n)-(j+1)*60*n));
 };
 const m5=groups(5),h1=groups(60),day=groups(1440);
 const spread=i=>Math.max(floor,bars[i-1].s*p);
 const begin=Date.parse('2026-11-03')/1000,end=Date.parse('2026-12-29')/1000;
 const setups=[[],[],[],[]];
 for(let i=2400;i<bars.length;i++){
  const {t,open}=bars[i];
  if(t<begin||t>=end||t-bars[i-200].t!==12000)continue;
  const b=bars.slice(i-200,i).reverse(),m=m5(t-60,12),h=h1(t,40),a=day(t,1);
  if([...m,...h,...a].some(x=>!x))continue;
  const atr=api.PriorATR(b),s=spread(i);
  if(s>atr||Math.abs(open-b[0].close)>.4*atr)continue;
  // Require the closed minute to break the prior candle in the entry direction.
  if(process.argv.includes('--confirm') && d*(b[0].close-(d>0?b[1].high:b[1].low))<=0)continue;
  for(let v=1;v<=3;v++)if(decide(b,m,h,a,d,v)>0)setups[v].push(i);
 }
 const [maximum,margin]={'Boom 500 Index':[190,16.46],'Crash 500 Index':[290,7.59],'Crash 100 Index':[80,31.29]}[sym];
 const grid=(x,dir)=>(dir>0?Math.ceil(x/p):Math.floor(x/p))*p;
 function run(v,mode,slots,daily,target,date){
  const label=['Cautious','A','B','C','D'][mode];
  const prefix=[sym,v,date,'2026-12-29',label,slots,daily,target];
  if(mode===4 && minimum>.10){
   console.log([...prefix,'below minimum','','','','','','','',''].join(','));return;
  }
  const cash=api.SpikeCash(mode,0),from=Date.parse(date)/1000;
  let book=[],bal=10000,base=bal,peak=bal,halt=0,lastDay=-1,losses=[],wins=0,n=0,dd=0,adds=0,high=0;
  const days=new Map(),entries=new Set(setups[v]);
  function close(pos,x,t){
   const profit=((x-pos.entry)*d-20*p-1)*pos.lots;
   const day=Math.floor(t/86400);
   days.set(day,(days.get(day)||0)+profit);
   bal+=profit;n++;
   if(profit>0){wins++;losses=[];}else losses.push(t);
   book.splice(book.indexOf(pos),1);
  }
  for(let i=2400;i<bars.length;i++){
   const c=bars[i],t=c.t;
   if(t<from)continue;
   if(!book.length && !entries.has(i) && t<end && Math.floor(t/86400)===lastDay)continue;
   const day=Math.floor(t/86400),s=spread(i),off=d<0?s:0,mark=c.open+off;
   let eq=bal,openRisk=0,used=0,usedMargin=0;
   for(const pos of book){
    eq+=((mark-pos.entry)*d-10*p)*pos.lots;
    openRisk+=(Math.max(0,(mark-pos.sl)*d+10*p)+1)*pos.lots;
    used+=pos.risk;usedMargin+=margin*pos.lots;
   }
   peak=Math.max(peak,eq);dd=Math.max(dd,peak-eq);
   if(day!==lastDay)base=eq;
   halt=api.SpikeHalt(eq,peak,base,daily,halt,day!==lastDay);
   lastDay=day;
   for(const pos of [...book])if(halt || t>=end || t-pos.t>=1800)close(pos,mark,t);
   if(t>=end||halt===2)break;
   if(!halt && entries.has(i) && book.length<slots && book.every(x=>d*(mark-x.entry)>=10*p) &&
       (!losses.length || t-losses.at(-1)>=1800) && (losses.length<3 || t-losses.at(-3)>7200)){
    const q=c.open+(d>0?s:0),pad=min+2*p+Math.max(s,20*p);
    const recent=bars.slice(i-5,i);
    const sl=grid(d>0?Math.min(c.open-pad,...recent.map(x=>x.low-p)):Math.max(c.open+s+pad,...recent.map(x=>x.high+s+p)),-d);
    const cost=Math.abs(q-sl)+20*p+1;
    const room=api.SpikeRoom(mode,cash,slots,used,openRisk,eq,peak,base,daily);
    const lots=api.SpikeSize(mode,.1,room,cost,minimum,maximum,step);
    if(lots && margin*lots<=(eq-usedMargin)*.2){
     if(lots*cost>room+1e-7)throw Error('risk breach');
     if(book.length)adds++;
     book.push({entry:q,sl,tp:target?grid(q+d*(target*cost+1+20*p),d):null,t,lots,risk:lots*cost});
     high=Math.max(high,book.length);
    }
   }
   for(const pos of [...book]){
    if(d*((d>0?c.low:c.high)+off-pos.sl)<=0)close(pos,d>0?Math.min(mark,pos.sl):Math.max(mark,pos.sl),t+60);
    else if(target && d*((d>0?c.high:c.low)+off-pos.tp)>=0)close(pos,pos.tp,t+60);
   }
   dd=Math.max(dd,peak-bal);
  }
  if(high>slots || book.length)throw Error('position accounting');
  console.log([...prefix,'ok',n,wins,(bal-10000).toFixed(2),Math.min(0,...days.values()).toFixed(2),dd.toFixed(2),adds,high,Number(halt===2)].join(','));
 }
 for(const date of ['2026-11-03','2026-12-01','2026-12-22','2026-12-28'])
 for(const v of [1,2,3])for(const mode of [0,1,2,3,4])for(const slots of [1,2,3])
 for(const daily of mode?[0,10]:[10])for(const target of mode?[3,0]:[3])run(v,mode,slots,daily,target,date);
}
