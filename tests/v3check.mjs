import {test} from 'node:test';
import assert from 'node:assert/strict';
import {api} from './adaptive.mjs';
const bars=()=>Array.from({length:52},()=>({open:100,close:100,high:100.5,low:99.5}));
for(const side of [1,-1]){
  test('direction and independent channel confirmation '+side,()=>{
    const b=bars();
    for(let i=1;i<=21;i++) b[i].close-=side*i*.02;
    b[0]={open:100,close:100+.7*side,high:100.8,low:99.2};
    const run=(d,m)=>api.Candidate(b,side,d,100+side,100,1,m);
    assert.equal(run(side,2),2);
    assert.equal(run(-side,2),-2);
    assert.equal(run(side,3),-4);
    b[0].high=105;
    assert.equal(run(side,0),-1);
  });
  test('reversal needs a sweep and recovery '+side,()=>{
    const b=bars();
    b[5].close+=.2;
    b[0]={open:100-.6*side,close:100-.2*side,high:100.8,low:99.2};
    assert.equal(api.Candidate(b,side,side,100,100,1,3),3);
    b[0].open=b[0].close;
    assert.equal(api.Candidate(b,side,side,100,100,1,3),-5);
  });
}
