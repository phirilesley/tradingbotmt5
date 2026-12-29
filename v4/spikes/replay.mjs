import fs from 'node:fs';
import {api} from '../../tests/daily.mjs';
const src=fs.readFileSync(new URL('../SpikeEntry.mqh',import.meta.url),'utf8');
const decide=Function('MathMax','MathMin','MathAbs','return function(b,m,h,daily,side,variant)'+src.slice(src.indexOf('{')).replace(/\b(?:int|double)\s+/g,'let '))(Math.max,Math.min,Math.abs);
console.log('symbol,variant,start,end,trades,wins,net,worst,overBudget');
for(const line of fs.readFileSync(process.argv[2],'utf8').trim().split(/\r?\n/)){
 const [sym,d,[step,lots,min,floor,p],raw]=JSON.parse(line);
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
  for(let v=1;v<=3;v++)if(decide(b,m,h,a,d,v)>0)setups[v].push(i);
 }
 for(let v=1;v<=3;v++)for(const date of ['2026-11-03','2026-12-01']){
  let next=0,losses=[],net=0,worst=0,skip=0,wins=0,count=0,days={};
  for(const i of setups[v]){
   const {t,open}=bars[i],day=Math.floor(t/86400);
   if(t<Date.parse(date)/1000||t<next||losses.length>=3&&t-losses.at(-3)<=7200)continue;
   const s=spread(i),q=open+(d>0?s:0),pad=min+2*p+Math.max(s,20*p);
   const recent=bars.slice(i-5,i);
   const sl=d>0?Math.min(open-pad,...recent.map(x=>x.low-p)):Math.max(open+s+pad,...recent.map(x=>x.high+s+p));
   const risk=Math.abs(q-sl)+20*p;
   if((risk+1)*lots>Math.min(2,10+(days[day]||0))){skip++;continue;}
   const tp=q+d*api.RangeGross(risk,1,20*p);
   let x,j;
   for(j=i;j<=i+30;j++){
    const c=bars[j],off=d<0?spread(j):0;
    if(j===i+30||c.t>=end){x=c.open+off;break;}
    if(d*((d>0?c.low:c.high)+off-sl)<=0){x=d>0?Math.min(c.open,sl):Math.max(c.open+off,sl);break;}
    if(d*((d>0?c.high:c.low)+off-tp)>=0){x=tp;break;}
   }
   const pnl=((x-q)*d-20*p-1)*lots;
   count++;net+=pnl;worst=Math.min(worst,pnl);
   const exit=bars[j].t+60,dd=Math.floor(exit/86400);
   days[dd]=(days[dd]||0)+pnl;next=exit;
   if(pnl>0){wins++;losses=[];}else{losses.push(exit);next+=1800;}
  }
  console.log([sym,v,date,'2026-12-29',count,wins,net.toFixed(2),worst.toFixed(2),skip].join(','));
 }
}
