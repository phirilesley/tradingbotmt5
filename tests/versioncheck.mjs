import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {api} from './daily.mjs';
const read=path=>readFileSync(path,'utf8');
for(const version of [3,4]){
  for(const [index,name] of ['StructureSpikeConfluenceEA','TrendPullbackEA','MultiRegimeEA','DerivDualHorizonEA'].entries()){
    test('V'+version+' '+name+' preserves V2 route',()=>{
      const src=read('v'+version+'/'+name+'.mq5');
      for(const code of [src,read(name+'.mq5')])assert.ok(code.includes('#define BOT '+(index+1)));
      assert.ok(src.includes('#define CLASSIC_RULES'));
      const engine=read('v'+version+'/Engine.mqh');
      assert.ok(engine.includes('if(BOT!=STRUCTURE) return false;'));
      assert.ok(engine.includes('else side=SelectSetup(b,BOT,direction,fast,slow,atr,which);'));
      assert.ok(engine.includes('input bool SignalsOnly=true'));
      assert.ok(!engine.includes('ACCOUNT_TRADE_MODE_REAL'));
    });
  }
}
test('dollar budget and daily halt',()=>{
  assert.equal(api.RemainingBudget(10000,10000,10000,0,.1),2);
  assert.equal(api.RemainingBudget(9991,10000,10000,.5,.1),.5);
  assert.equal(api.HaltLevel(9990,10000,10000,0,false),1);
  assert.equal(api.HaltLevel(9998,10000,10000,1,false),1);
  assert.equal(api.HaltLevel(9998,9998,10000,1,true),0);
  assert.equal(api.HaltLevel(9499,9500,10000,0,true),2);
  assert.equal(api.RoundLots(2,11,.2,10,.01),0);
});
test('gross break-even and trailing do not loosen stops',()=>{
  for(const d of [1,-1]) {
    const stop=100-2*d;
    assert.equal(api.DollarStop(d,100,100+d,stop,1),stop);
    assert.equal(api.DollarStop(d,100,100+2*d,stop,1),100);
    assert.equal(api.DollarStop(d,100,100+3*d,stop,1),100+1.75*d);
    assert.equal(api.DollarStop(d,100,100+3*d,100+2*d,1),100+2*d);
  }
});

test('earlier stop and shallow entries on both sides',()=>{
 for(const d of [1,-1]){
   assert.equal(api.DollarStop(d,100,100+1.5*d,100-d,1),100);
   assert.equal(api.DollarStop(d,100,100+2.5*d,100-d,1),100+1.25*d);
   const b=Array.from({length:52},(_,i)=>({open:100,high:100.4,low:99.6,close:100-i*.01*d}));
   b[0].close=100+.3*d;
   assert.equal(api.SmallMove(b,d,100,100-d,1),4);
   b[21].close=b[1].close;
   b[0].high=101;b[0].low=99;
   assert.equal(api.SmallMove(b,d,100+d,100,1),5);
 }
});
test('index entries need both closed trends and respect side',()=>{
 for(const d of [1,-1]){
   const b=Array.from({length:52},()=>({open:100,high:100.5,low:99.5,close:100}));
   b[0]={open:100,high:101,low:99,close:100+.7*d};
   assert.equal(api.IndexEntry(b,d,d,d,1),7);
   assert.equal(api.IndexEntry(b,d,-d,d,1),-2);
   assert.equal(api.IndexEntry(b,d,d,-d,1),-2);
   b[0].close=100+.4*d;b[1].close=100-.2*d;
   assert.equal(api.IndexEntry(b,d,d,d,1),6);
   assert.equal(api.IndexStop(d,100,100+d,100-d,1),100);
   assert.equal(api.IndexStop(d,100,100+1.5*d,100-d,1),100+.5*d);
   assert.equal(api.IndexStop(d,100,100+1.5*d,100+d,1),100+d);
 }
});
test('index filters mirror both directions and disabled mode preserves signals',()=>{
 for(const d of [1,-1]){
  const b=Array.from({length:52},()=>({open:100,high:100.5,low:99.5,close:100}));
  const run=(route=0,on=true)=>api.FilterIndex(b,d,7,1,route,on);
  b[0]={open:100,high:d>0?100.9:100.1,low:d>0?99.9:99.1,close:100+.8*d};
  assert.equal(run(),7);
  assert.equal(run(6),-11);
  assert.equal(api.FilterIndex(b,d,6,1,6,true),6);
  b[1].high=103;
  assert.equal(run(),-12);
  assert.equal(run(0,false),7);
  b[1].high=100.5;
  b[5].close=100-2*d;
  assert.equal(run(),-13);
  b[5].close=100;
  b[0].close=100+.6*d;
  assert.equal(run(),-14);
  assert.equal(api.FilterIndex(b,d,-2,1,0,true),-2);
 }
});

test('V4 range signals separate reversals and breaks on both sides',()=>{
  const check=(open,close,high,low,mode)=>api.RangeSignal([{open,close,high,low},...Array(20).fill({high:110,low:100})],2,mode);
  assert.equal(check(100,101,102,99,5),1);
  assert.equal(check(110,109,111,108,5),-1);
  assert.equal(check(109,111,112,108,6),1);
  assert.equal(check(101,99,102,98,6),-1);
  assert.equal(check(100,101,102,99,6),0);
  assert.equal(check(109,111,112,108,5),0);
  assert.equal(check(100,101,106,98,5),0);
  assert.equal(check(109,110.1,111,108,6),0);
});
test('Range target covers three times reserved loss after estimated costs',()=>{
  for(const [loss,fee,slip,lots] of [[20,0,0,.05],[30,10,2,.05],[40,10,2,.03]]){
    const gross=api.RangeGross(loss,fee,slip);
    assert.ok(Math.abs((gross-fee-slip)*lots-3*(loss+fee)*lots)<1e-8);
  }
});

test('Range alternatives distinguish near touches, trend and retest in both directions',()=>{
  const bar=(open,close,low,high)=>({open,close,low,high});
  const h=Array.from({length:52},()=>bar(105,105,100,110));
  function mirrored(mode){
    assert.equal(api.ExtraRange(h,2,mode),1);
    assert.equal(api.ExtraRange(h.map(b=>bar(210-b.open,210-b.close,210-b.high,210-b.low)),2,mode),-1);
  }
  h[0]=bar(101,102,100.5,103);
  assert.equal(api.RangeSignal(h,2,5),0);
  mirrored(7);
  h[0]=bar(106,109,105,109);
  h[1]=bar(107,106,105,108);
  h[2]=bar(106,109,106,109);
  h[12]=bar(103,102,101,104);
  mirrored(8);
  h[0]=bar(110,112,109.8,113);
  h[1]=bar(109,111,108,112);
  mirrored(9);
  h[1].close=110;
  assert.equal(api.ExtraRange(h,2,9),0);
});

test('Range entries split one budget and stop at three tickets',()=>{
  assert.equal(api.RangeBudget(2,0,0,3),1.2);
  assert.ok(Math.abs(api.RangeBudget(2,1.2,1,3)-.44)<1e-9);
  assert.ok(Math.abs(api.RangeBudget(2,1.64,2,3)-.36)<1e-9);
  assert.equal(api.RangeBudget(2,0,3,3),0);
  assert.equal(api.RangeBudget(2,2.1,1,3),0);
  assert.equal(api.RangeBudget(.06,.1,1,3),.06);
  assert.equal(api.RangeBudget(2,0,0,1),2);
  for(let i=0;i<=200;i++)for(let n=1;n<=2;n++){
    const used=i/100;
    assert.ok(api.RangeBudget(2,used,n,3)+used<=2.0000001);
  }
});
test('09:15 rejected stop fails buffered distance on both sides',()=>{
  const min=api.RangeClearance(6.7,1,1);
  assert.ok(70117-70109.2<min);
  assert.ok(70125.8-70118<min);
  assert.ok(69698.5-69674.8>min);
  assert.ok(api.RangeClearance(6.7,3,1)>min);
});

test('Spike risk choices, daily limit and peak protection',()=>{
  assert.deepEqual([0,1,2,3,4,5].map(m=>api.SpikeCash(m,17)),[2,10,25,50,0,17]);
  assert.equal(api.SpikeRoom(3,50,3,0,0,10000,10000,10000,10),10);
  assert.equal(api.SpikeRoom(3,50,3,0,0,10000,10000,10000,0),50);
  assert.ok(Math.abs(api.SpikeRoom(0,2,3,1.6,2,10000,10000,10000,10)-.4)<1e-8);
  assert.equal(api.SpikeHalt(9990,10000,10000,10,0,false),1);
  assert.equal(api.SpikeHalt(9990,10000,10000,0,0,false),0);
  assert.equal(api.SpikeHalt(9500,10000,10000,0,0,false),2);
  assert.equal(api.SpikeHalt(9990,10000,10000,0,1,false),1);
});
test('Spike lot limits reject invalid fixed sizes without upsizing',()=>{
  assert.equal(api.SpikeSize(4,.1,500,30,.2,190,.01),0);
  assert.equal(api.SpikeSize(4,.1,500,30,.1,80,.01),.1);
  assert.equal(api.SpikeSize(4,.105,500,30,.1,80,.01),0);
  assert.equal(api.SpikeSize(4,.1,2,30,.1,80,.01),0);
  for(const m of [0,1,2,3,5]) for(const price of [.5,3,19,100,1000]){
    const limit=api.SpikeCash(m,17);
    assert.ok(api.SpikeSize(m,.1,limit,price,.2,190,.01)*price<=limit+1e-8);
  }
});
