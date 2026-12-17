// electron scripts/pixel-perfect.cjs — exercise the real board through its pointer events.
const {app, BrowserWindow} = require('electron');
const fs = require('node:fs'), path = require('node:path');
const assert = require('node:assert/strict');
const dir = path.resolve(__dirname,'../dist/pixel-perfect');
fs.mkdirSync(dir,{recursive:true});
app.setPath('userData',path.join(dir,'test-profile'));
const log=[];
function testBoard() {
  const {mates}=window.IsleElements;
  const settings={characters:{user:{skin:'office'}}}, progress={owned:[]};
  let icons={};
  let lang='zh';
  const kit={
    L:(zh,en)=>lang==='zh'?zh:en, esc:String, settings:()=>settings, progress:()=>progress,
    live:fn=>fn(), addIcons:items=>{icons=items;}, desk:{on(){}},
    ic:name=>'<svg viewBox="0 0 24 24" class="ic">'+(icons[name]||'')+'</svg>',
    plate:cls=>{const el=document.createElement('div');el.className='plate '+cls;return el;}
  };
  mates.open('studio');
  const page=mates.make(970,kit);
  document.body.append(page.el);
  const query=s=>page.el.querySelector(s);
  const update=()=>page.update(performance.now());
  const click=s=>{query(s).click(); update();};
  update();
  click('[data-mode=draw]');
  const stroke=points=>{
    const canvas=query('.mt-board'), r=canvas.getBoundingClientRect();
    const send=(name,[x,y])=>canvas.dispatchEvent(new PointerEvent(name,{
      bubbles:true,pointerId:1,button:0,clientX:r.left+x*6+3,clientY:r.top+y*6+3
    }));
    points.forEach((point,i)=>send(i?'pointermove':'pointerdown',point));
    send('pointerup',points.at(-1));
    update();
  };
  const pixels=()=>{
    const canvas=query('.mt-board'), ctx=canvas.getContext('2d'), out=[];
    for(let y=0;y<44;y++)for(let x=0;x<48;x++){
      const [r,g,b,a]=ctx.getImageData(Math.floor((6*x+3)*devicePixelRatio),Math.floor((6*y+3)*devicePixelRatio),1,1).data;
      if(a>200) out.push([x,y,r,g,b]);
    }
    return out;
  };
  function check(cond,name){if(!cond)throw Error(name); }
  const toggle='[data-perfect]';
  const undo=()=>click('[data-undo]');
  check(query(toggle).ariaPressed==='true','default on');
  click('[data-mirror]');
  const path=[[2,2],[3,2],[3,2],[3,3],[4,3],[4,4]];
  stroke(path);
  check(JSON.stringify(pixels().map(p=>p.slice(0,2)))==='[[2,2],[3,3],[4,4]]','diagonal');
  undo();
  check(pixels().length===0,'undo');
  click(toggle);
  check(query(toggle).ariaPressed==='false','toggle off');
  stroke(path);
  check(pixels().length===5,'unfiltered');
  undo();
  click(toggle);
  stroke([[2,2],[3,2]]);
  stroke([[3,2],[3,3]]);
  check(pixels().length===3,'separate strokes');
  click('[data-clear]');
  stroke([[6,5]]);
  click('.mt-pc');
  stroke([[41,5]]);
  const before=JSON.stringify(pixels());
  click('[data-mirror]');
  click('[data-pen="#ffffff"]');
  stroke([[5,5],[6,5],[6,6]]);
  check(pixels().length===6,'mirror');
  click('[data-tool=erase]');
  stroke([[5,5],[6,5],[6,6]]);
  check(JSON.stringify(pixels())===before,'eraser and old colours');
  undo();undo();
  check(JSON.stringify(pixels())===before,'two undos');
  click('[data-clear]');
  click('[data-tool=pen]');
  stroke([[23,0],[24,0],[24,1]]);
  check(pixels().length===4,'mirror axis');
  undo();click('[data-mirror]');
  stroke([[0,0],[47,0],[47,43]]);
  check(pixels().length===90,'fast drag');
  undo();
  click('[data-tool=fill]');
  stroke([[8,8]]);
  check(pixels().length===48*44,'fill');
  undo();
  click('[data-tool=pen]');
  click('[data-mirror]');
  const line=[[6,29],[6,23],[7,23],[7,22],[8,22],[8,21],[9,21],[9,20],[10,20],[10,19],[11,19],[11,18],[15,14],[16,14],[16,13],[17,13],[17,12],[18,12],[18,11],[19,11],[19,10],[23,10]];
  stroke(line);
  window.changeLang=()=>{lang='en';update();};
  return 'diagonal, undo, toggling, separate strokes, mirror, eraser, colours, fast drag, fill';
}
app.whenReady().then(async()=>{
  const file=path.join(dir,'test.html');
  const src='../../src/';
  fs.writeFileSync(file,'<!doctype html><meta charset="utf-8">'+
    ['isle','mates'].map(n=>'<link rel="stylesheet" href="'+src+'renderer/isle/'+n+'.css">').join('')+
    '<style>body{background:#203152;height:338px;width:970px}svg.ic{fill:currentColor;width:14px;height:14px}</style><body>'+
    ['shared/catalog','shared/png','shared/art','shared/sprites','renderer/common','renderer/isle/mates'].map(n=>'<script src="'+src+n+'.js"></script>').join(''));
  const w=new BrowserWindow({show:false,frame:false,width:970,height:338,webPreferences:{sandbox:true,backgroundThrottling:false}});
  const wc=w.webContents;
  wc.on('console-message',(_,level,text)=>{if(level>=3)log.push(text)});
  await w.loadFile(file);
  log.push(await wc.executeJavaScript('('+testBoard.toString()+')()'));
  for(const lang of ['zh','en']){
    if(lang==='en') await wc.executeJavaScript('window.changeLang()');
    await wc.executeJavaScript('document.fonts.ready.then(()=>true)');
    const fits=await wc.executeJavaScript("Array.from(document.querySelectorAll('.mt-pill,.mt-board,.mt-name')).every(el=>{const r=el.getBoundingClientRect();return r.left>=0 && r.top>=0 && r.right<=innerWidth && r.bottom<=innerHeight})");
    fs.writeFileSync(path.join(dir,lang+'.png'),(await wc.capturePage()).toPNG());
    assert.ok(fits,lang+' tools must fit');
  }
  log.push('PASS');
}).catch(e=>log.push(String(e.stack))).finally(()=>{
  fs.writeFileSync(path.join(dir,'result.txt'),log.join('\n'));
  app.exit(log.at(-1)==='PASS'?0:1);
});
