'use strict';
const { test }=require('node:test');
const assert=require('node:assert/strict');
const S=require('../src/shared/sprites');
const M=require('../src/creator/model');

const sample = {ms:100,pal:['#ffaabb80','#102030'],px:'2110.AB'};
const rest = {mode:'loop',frames:[sample]};
test('transparent pixels and full colour survive palette and run encoding',()=>{
  const pic=Array.from({length:2112},(_,i)=>i%9?'#'+i.toString(16).padStart(6,'0')+'80':null);
  assert.deepEqual(S.unpackFrame(S.packFrame(pic)),pic);
  assert.deepEqual(S.packFrame(S.unpackFrame(sample),100),sample);
});
test('clipboard and atlas placement use the logical untrimmed canvas',()=>{
  assert.deepEqual(M.layout({frame:{x:3,y:2,w:10,h:12},sourceSize:{w:24,h:32},spriteSourceSize:{x:6,y:7}},20,15),
    {x:3,y:2,w:10,h:12,left:18,top:19,dw:10,dh:12});
  assert.equal(M.layout({frame:{x:0,y:0,w:96,h:88}},96,88).dw,48);
  assert.equal(M.grid(96,88,48,44).length,4);
  assert.throws(()=>M.grid(90,88,48,44));
  assert.throws(()=>M.layout({frame:{x:2,y:2,w:10,h:12}},11,12));
  assert.throws(()=>M.layout({rotated:true},48,44));
});
test('tag names, order, timing, default poses and once mode',()=>{
  const xs=[sample,{...sample,ms:200},{...sample,ms:350}];
  const m=M.split(xs,[{name:'idle',from:0,to:0},{name:'工作',from:0,to:2,direction:'pingpong'},
    {name:'happy',from:0,to:1,direction:'reverse'}]);
  const clips=S.decodeMotion(m);
  assert.equal(S.motionClip(clips,'rest'),null);
  assert.equal(S.motionClip(clips,'type'),clips.work);
  assert.equal(S.motionClip(clips,'sleep'),null);
  assert.deepEqual([0,99,100,300,650,850].map(t=>S.motionIndex(clips.work,t)),[0,0,1,2,3,0]);
  assert.equal(S.motionIndex(clips.done,999),1);
  assert.equal(clips.done.frames[0].ms,200);
  assert.throws(()=>M.split(xs,[{name:'bad',from:0,to:0}]));
});
test('animation data validation and safe movement',()=>{
  for(const px of ['2111.AB','2110.AC','2110.A','0.2110.AB','2112.1'])assert.throws(()=>S.unpackFrame({...sample,px}));
  assert.throws(()=>S.decodeMotion({rest:{...rest,frames:Array(181).fill(sample)}}));
  assert.throws(()=>S.decodeMotion({rest:{...rest,frames:[{...sample,pal:['red','blue']}]}}));
  assert.throws(()=>M.shift(rest,0,1));
  assert.equal(S.unpackFrame(M.shift(rest,0,-1).frames[0])[2111-48],'#102030');
});
test('two actors wearing the same skin keep independent clocks and restart after a pose change',()=>{
  const motion={rest,walk:{mode:'once',frames:[sample,{...sample,pal:['#123456','#987654']}]}};
  S.useDrawings([{id:'test',art:{motion}}]);
  const seen=[];
  const ctx={save(){},restore(){},translate(){},fillRect(){seen.push(this.fillStyle)}};
  function frame(actorId,pose,now) {
    seen.length=0;
    S.drawCharacterAt(ctx,2,0,0,'draw:test',pose,0,S.colorsFor('test'),1,{actorId,now});
    return seen.slice();
  }
  const a=frame('x','walk',0),b=frame('x','walk',120);
  assert.notDeepEqual(a,b);
  assert.deepEqual(frame('y','walk',120),a);
  frame('x','rest',140);
  assert.deepEqual(frame('x','walk',160),a);
});
