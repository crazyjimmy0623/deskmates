'use strict';
const $=id=>document.getElementById(id);
const S=window.Sprites, M=window.CreatorModel;
const request=data=>window.creator ? window.creator.request(data) : window.webkit.messageHandlers.creator.postMessage(data);
const labels=['待機','走路','工作','打字','指令','閱讀','畫畫','玩遊戲','等待','完成','睡覺','跳舞','被抓起','被甩出','跌倒','爬起來','跳躍'];
const historyStack=[];
const groups=[
  ['日常','Daily','rest','walk','sleep','dance'],
  ['活動','Tasks','work','type','command','read','paint','game','wait','done'],
  ['互動','Play','dangle','throw','fall','rise','jump']
];
let visible=0;
let zh=true, motion={}, pose='rest', selected=0, playing=true, start=0, clips={}, busy=false;
const L=(a,b)=>zh?a:b;
const current=()=>motion[pose];
const title=key=>L(labels[S.MOTIONS.indexOf(key)],key.charAt(0).toUpperCase()+key.slice(1));
function notice(s,error=false){$('notice').textContent=s;$('notice').classList.toggle('error',error);}
function problem(e){
  const errors={
    tag:L('標籤重複或無法辨識，請對照動作名稱或範本。','Unknown or duplicate tag. See template.'),
    pair:L('請放入 PNG，或同時選取 Aseprite 匯出的 PNG 和 JSON。','Choose PNG files or an Aseprite PNG and JSON together.'),
    rotate:L('請關閉圖集旋轉再匯出。','Disable rotation before exporting.'),
    grid:L('圖集寬高必須能整除每格尺寸。','Cell size must divide sheet dimensions.'),
    clip:L('再移動就會切到角色。','That would crop the character.'),
    empty:L('待機第一格不能是空白。','The first rest frame must contain pixels.'),
    size:L('動畫資料過大，請減少格數或顏色。','Reduce frames or colours.'),
    limit:L('最多 180 格，單圖上限 1600 萬像素，檔案合計 64 MB。','Max 180 frames, 16 MP each, 64 MB total.')
  };
  notice(errors[e.message]||L('無法處理，請確認格式、格數和檔案權限。','Check format, frame count and file permissions.'),true);
}
function thumbnail(f){
  const c=document.createElement('canvas');c.width=48;c.height=44;
  const ctx=c.getContext('2d');
  S.unpackFrame(f).forEach((color,i)=>{if(color){ctx.fillStyle=color;ctx.fillRect(i%48,Math.floor(i/48),1,1);}});
  return c;
}
function play(value){
  playing=value;
  start=performance.now();
  $('play').textContent=value?'Ⅱ':'▶';
  $('play').ariaLabel=value?L('暫停','Pause'):L('播放','Play');
}
function buildActions(){
  for(const [cn,en,...keys] of groups){
    const group=document.createElement('div'), label=document.createElement('span');
    label.textContent=L(cn,en);
    group.append(label);
    for(const key of keys){
      const b=document.createElement('button');
      b.textContent=title(key);
      b.value=key;
      b.onclick=()=>{pose=key;selected=0;play(true);redraw();notice('');};
      group.append(b);
    }
    $('actions').append(group);
  }
}
function redraw(){
  for(const b of $('actions').querySelectorAll('button')){
    b.classList.toggle('active',pose===b.value);
    b.setAttribute('aria-pressed',String(pose===b.value));
    const count=motion[b.value]?.frames.length;
    b.classList.toggle('loaded',!!count);
    b.title=b.value+(count?' · '+count+L(' 格',' frames'):'');
  }
  const c=current();
  $('progress').textContent=Object.keys(motion).length+' / '+S.MOTIONS.length;
  $('undo').disabled=!historyStack.length;
  $('action').textContent=title(pose);
  $('choose').textContent=c?L('拖入 PNG 取代這個動作','Drop PNG to replace action'):L('拖放或貼上 PNG','Drop or paste PNG');
  $('caption').textContent=title(pose)+'  ·  '+(!motion.rest?L('範例角色','Sample'):c?c.frames.length+L(' 格',' frames'):L('自動動作','Automatic'));
  $('timeline').hidden=!c;
  $('empty').hidden=!!c;
  $('empty').querySelector('p').textContent=motion.rest?L('沿用自動動作，或匯入圖片自訂「'+title(pose)+'」。','Use the automatic pose or import your own frames.'):L('一張 PNG 就能開始，其他動作會自動補上。','Start with one PNG. Missing actions animate automatically.');
  visible=selected;
  $('mode').value=c?.mode||'loop';
  $('ms').value=c?.frames[selected]?.ms||'';
  for(const id of ['mode','duplicate','png','ms','speed','up','down','left','right']) $(id).disabled=!c;
  $('remove').disabled=!c||(pose==='rest'&&c.frames.length===1);
  $('save').disabled=$('bundle').disabled=!motion.rest;
  $('position').textContent='';
  $('frames').replaceChildren(...(c?.frames||[]).map((f,i)=>{
    const b=document.createElement('button');b.title=(i+1)+' · '+f.ms+' ms';b.append(thumbnail(f));
    b.classList.toggle('selected',i===selected);
    b.onclick=()=>{selected=i;play(false);redraw();};return b;
  }));
  const b=$('frames').children[selected];
  if(b) b.scrollIntoView({block:'nearest',inline:'nearest'});
}
function update(next,key=pose,i=0,record=true,autoplay=true){
  const parsed=next.rest?S.decodeMotion(next):{};
  if(record){
    historyStack.push({motion,pose,selected,name:$('name').value});
    if(historyStack.length>12)historyStack.shift();
  }
  motion=next;pose=key;selected=i;clips=parsed;
  S.setDrawing('preview',motion.rest?{motion}:null);
  play(autoplay);redraw();
}
function change(fn){
  try{
    const next=structuredClone(motion);
    const idx=fn(next[pose],next);
    update(next,pose,idx??selected,true,false);
    notice('');
  }catch(e){redraw();problem(e);}
}
async function load(files){
  if(busy)return;
  busy=true;
  try{
    const grid=$('sheet').checked;
    const incoming=await M.read(files,pose,grid?+$('w').value:0,grid?+$('h').value:0);
    const next=incoming.replace?incoming.motion:{...motion,...incoming.motion};
    if(!next.rest) next.rest={frames:[Object.values(next)[0].frames[0]],mode:'loop'};
    update(next,Object.hasOwn(incoming.motion,pose)?pose:Object.keys(incoming.motion)[0]);
    if(!$('name').value||incoming.replace)$('name').value=incoming.name.slice(0,12);
    notice(L('已載入。再匯入會替換對應動作，.deskmate 會替換整套。','Loaded. Import replaces matching actions. A .deskmate replaces the set.'));
  }catch(e){problem(e);}finally{busy=false;}
}
function animate(now){
  const ctx=$('preview').getContext('2d');
  const c=current(), clip=clips[pose];
  const elapsed=playing?now-start:c?c.frames.slice(0,selected).reduce((n,f)=>n+f.ms,0):0;
  const index=clip?S.motionIndex(clip,elapsed):0;
  visible=c&&index>=c.frames.length?2*c.frames.length-index-2:index;
  if(c){
    const pos=(visible+1)+' / '+c.frames.length;
    if($('position').textContent!==pos){
      $('position').textContent=pos;
      $('frames').querySelector('.playing')?.classList.remove('playing');
      $('frames').children[visible]?.classList.add('playing');
    }
  }
  ctx.clearRect(0,0,64,56);
  const skin=motion.rest?'draw:__preview':'office';
  S.drawCharacterAt(ctx,2,0,0,skin,pose,Math.floor(elapsed/150),S.colorsFor('preview'),1,{elapsed,prop:false});
  if(clip?.once && playing && elapsed>=clip.duration){selected=clip.frames.length-1;play(false);redraw();}
  requestAnimationFrame(animate);
}
async function output(action,extra={}){
  if(busy)return;
  busy=true;
  try{
    const data=await request({action,name:$('name').value.trim()||'Deskmate',motion,...extra});
    if(data?.error)notice(data.error,true);
    else if(!data?.canceled)notice(action==='save'?L('已另存並穿戴。','Saved and equipped.'):L('匯出完成。','Exported.'));
  }catch(e){problem(e);}finally{busy=false;}
}
async function init(){
  const info=await request({action:'init'});
  zh=info.zh;
  if(!zh){
    document.documentElement.lang='en';
    document.querySelectorAll('[data-en]').forEach(el=>{
      if(el.tagName==='INPUT')el.placeholder=el.dataset.en;else el.textContent=el.dataset.en;
    });
  }
  document.title='Deskmates · '+L('匯入角色','Import character');
  $('target').textContent=info.who?L('穿戴對象 · ','For ')+info.who:'';
  $('name').value=info.name||'';
  buildActions();
  for(const id of ['buddy','ghost']){
    S.drawCharacterAt($(id).getContext('2d'),2,0,0,'office',id==='buddy'?'type':'rest',0,S.colorsFor('preview'),1,{prop:false});
  }
  $('undo').onclick=()=>{
    const entry=historyStack.pop();
    if(!entry)return;
    update(entry.motion,entry.pose,entry.selected,false,false);
    $('name').value=entry.name;
    notice(L('已復原。','Undone.'));
  };
  $('browse').onclick=()=>$('files').click();
  $('files').onchange=e=>{load(Array.from(e.target.files));e.target.value='';};
  window.ondragover=e=>{e.preventDefault();document.body.classList.add('drag');};
  window.ondragleave=()=>document.body.classList.remove('drag');
  window.ondrop=e=>{e.preventDefault();document.body.classList.remove('drag');load(e.dataTransfer.files);};
  window.addEventListener('paste',e=>{if(e.clipboardData?.files.length){e.preventDefault();load(e.clipboardData.files);}});
  $('sheet').onchange=e=>{$('dimensions').hidden=!e.target.checked;};
  // A mouse wheel scrolls the frames sideways.
  $('frames').addEventListener('wheel',e=>{
    const row=$('frames');
    if(row.scrollWidth<=row.clientWidth||Math.abs(e.deltaY)<=Math.abs(e.deltaX))return;
    row.scrollLeft+=e.deltaY;
    e.preventDefault();
  },{passive:false});
  $('play').onclick=()=>{
    if(playing){selected=visible;play(false);redraw();}
    else play(true);
  };
  $('mode').onchange=e=>change(c=>{c.mode=e.target.value;});
  $('ms').onchange=e=>change(c=>{c.frames[selected].ms=+e.target.value;});
  $('speed').onclick=()=>change(c=>{for(const f of c.frames)f.ms=+$('ms').value;});
  $('duplicate').onclick=()=>change(c=>{c.frames.splice(selected,0,structuredClone(c.frames[selected]));return selected+1;});
  $('remove').onclick=()=>change((c,next)=>{c.frames.splice(selected,1);if(!c.frames.length)delete next[pose];return Math.max(0,selected-1);});
  for(const [dir,delta] of Object.entries({left:[-1,0],right:[1,0],up:[0,-1],down:[0,1]})){
    $(dir).onclick=()=>change((c,next)=>{next[pose]=M.shift(c,...delta);});
  }
  let rendered=false;
  for(const b of $('scenes').children)b.onclick=()=>{
    $('room').hidden=b.value!=='room';
    if(!rendered&&!$('room').hidden){
      const r=Iso.starterRoom(),ctx=$('room').getContext('2d');
      const {w,h}=Iso.size(r);
      $('room').width=w; $('room').height=h;
      ctx.imageSmoothingEnabled=false;
      Iso.drawRoom(ctx,r,1,()=>({frame:0,active:false,now:1,hour:17,weather:null,meeting:true}),[]);
      rendered=true;
    }
    $('stage').className=b.value;
    for(const btn of $('scenes').children){btn.classList.toggle('active',b===btn);btn.setAttribute('aria-pressed',String(b===btn));}
  };
  $('scenes').firstElementChild.click();
  $('save').onclick=()=>output('save');
  $('bundle').onclick=()=>output('export');
  $('png').onclick=()=>output('export',{png:thumbnail(current().frames[selected]).toDataURL().split(',')[1]});
  $('template').onclick=()=>output('template');
  redraw();

  try {
    if(info.art?.motion)update(info.art.motion,'rest',0,false);
    else if(info.art?.base)update({rest:{mode:'loop',frames:[S.packFrame(S.decodeArt(info.art.base))]}},'rest',0,false);
  } catch(e){problem(e);}
  requestAnimationFrame(animate);
}
init().catch(problem);
