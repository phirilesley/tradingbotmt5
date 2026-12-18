import { strict as assert } from 'node:assert';
import { test } from 'node:test';
import { api, signal } from './rules.mjs';

const bar = (open,high,low,close) => ({open,high,low,close});
const sample = () => Array.from({length:52}, () => bar(100,100.5,99.5,100));

test('broken levels never count as intact support or resistance', () => {
  for (const d of [1,-1]) {
    assert.equal(api.NearLevel(d,100-d*5,100,1),false);
    assert.equal(api.NearLevel(d,100+d*.2,100,1),true);
    assert.equal(api.NearLevel(d,100+d*.5,100,1),false);
  }
});
test('size respects remaining daily, portfolio and drawdown budgets', () => {
  assert.equal(api.RemainingBudget(10000,10000,10000,0,.1),10);
  assert.equal(api.RemainingBudget(9902,10000,10000,0,.1),2);
  assert.equal(api.RemainingBudget(9902,10000,10000,3,.1),0);
  assert.equal(api.RemainingBudget(10000,10000,10000,28,.1),2);
  assert.equal(api.RemainingBudget(9503,9503,10000,1,.1),2);
});
test('daily halt survives recovery until next day', () => {
  assert.equal(api.HaltLevel(9900,10000,10000,0,false),1);
  assert.equal(api.HaltLevel(9950,10000,10000,1,false),1);
  assert.equal(api.HaltLevel(9950,9950,10000,1,true),0);
});
test('peak halt persists across rollover', () => {
  assert.equal(api.HaltLevel(9500,10000,10000,1,false),2);
  assert.equal(api.HaltLevel(9999,9999,10000,2,true),2);
});
test('a close needs both server confirmation and absence of the position', () => {
  assert.equal(api.ExitVerified(false,false,true),false);
  assert.equal(api.ExitVerified(true,false,true),false);
  assert.equal(api.ExitVerified(true,true,true),false);
  assert.equal(api.ExitVerified(true,true,false),true);
});
test('retry respects delay, rollover, late fills and unrelated open trades', () => {
  assert.equal(api.NeedsExitCheck(1,true,1,104,105),false);
  assert.equal(api.NeedsExitCheck(1,true,1,105,105),true);
  assert.equal(api.NeedsExitCheck(0,true,1,106,105),true);
  assert.equal(api.NeedsExitCheck(2,false,1,106,105),true);
  assert.equal(api.NeedsExitCheck(0,false,1,106,105),false);
});
test('minimum volume cannot round risk up', () => {
  assert.equal(api.RoundLots(1,150,.01,2,.01),0);
  assert.equal(api.RoundLots(10,150,.01,2,.01),.06);
  for (const loss of [1.2,11,733,2000])
    for (let i=1;i<=100;i++) assert.ok(api.RoundLots(i,loss,.01,3,.01)*loss<=i);
});
test('a losing trade cannot trigger break-even, trailing never loosens', () => {
  for(const d of [1,-1]) {
    const sl=100-d*2;
    for(const move of [-4,-2,0,1.9])
      assert.equal(api.ImprovedStop(d,100,100+d*move,sl,2,1),sl);
    assert.equal(api.ImprovedStop(d,100,100+d*2,sl,2,1),100);
    assert.equal(api.ImprovedStop(d,100,100+d*5,sl,2,1),100+3*d);
    assert.equal(api.ImprovedStop(d,100,100+d*5,100+4*d,2,1),100+4*d);
  }
});
test('spike strategy requires directional confirmation', () => {
  const b=sample();
  b[0]=bar(99.6,99.9,98.6,99.8);
  assert.equal(signal(b,1,1,0,0),1);
  b[0]=bar(99.8,99.9,98.6,99.6);
  assert.equal(signal(b,1,1,0,0),0);
});
test('double bottom requires a fresh neckline break', () => {
  const b=sample();
  b[5].low=98; b[12].low=98.1;
  assert.equal(api.NecklineBreak(b,1,1),false);
  b[0]=bar(100,101.5,99.5,101);
  assert.equal(api.NecklineBreak(b,1,1),true);
  b[1]=b[0];
  assert.equal(api.NecklineBreak(b,1,1),false);
});
test('pullback respects trend and recovery', () => {
  const b=sample();
  b[0]=bar(100,101,99.9,100.8);
  assert.equal(signal(b,2,1,100,99),2);
  assert.equal(signal(b,2,-1,100,99),0);
  b[0]=bar(100,100.1,99,99.2);
  assert.equal(signal(b,2,-1,100,101),-2);
});
test('retest is directional and separate from quiet range logic', () => {
  const b=sample();
  b[3].low=97;
  b[1]=bar(100,101,100,100.9);
  b[0]=bar(100.6,101,100.45,100.85);
  assert.equal(signal(b,3,1,100,99),5);
  assert.equal(signal(b,3,-1,100,99),0);
  b[1]=bar(100,100.5,99.5,100);
  b[2]=bar(100,102,98,100.2);
  b[3].low=99.5;
  b[0]=bar(98.1,98.5,97.8,98.4);
  assert.equal(signal(b,3,1,100,100),0);
  b[1]=bar(98.5,98.6,98,98.3); b[21]=b[1];
  assert.equal(signal(b,3,1,100,100),6);
});
