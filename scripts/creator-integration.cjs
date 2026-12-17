// Run with electron scripts/creator-integration.cjs. No connection to the user's save or sync.
const { app, BrowserWindow, dialog } = require('electron');
const fs = require('node:fs'), path = require('node:path'), assert = require('node:assert/strict');
const tmp = fs.mkdtempSync(path.join(app.getPath('temp'), 'desk-creator-'));
app.setPath('userData', tmp);
const out = path.resolve(__dirname, '../dist/creator-check');
fs.mkdirSync(out, { recursive: true });
const wait = ms => new Promise(r => setTimeout(r, ms));
const log = [];
app.on('browser-window-created', (_, w) => {
  w.hide();
  w.webContents.setBackgroundThrottling(false);
  w.webContents.on('console-message', (_, level, message) => { if (level >= 3) log.push('error: ' + message); });
});
async function test() {
  const { Store } = require('../src/main/store');
  const { Actors } = require('../src/main/actors');
  const S = require('../src/shared/sprites');
  const store = new Store();
  assert.equal(path.dirname(store.file), tmp);
  require('../src/main/creator')({ store, ...require('../src/main/character-edits').characterEdits(store) });
  // Only the OS path picker is stubbed. Bytes are written by the actual exporter.
  dialog.showSaveDialog = async (_, {filters}) => ({canceled:false, filePath:path.join(out, 'test.' + filters[0].extensions[0])});
  const launcher = new BrowserWindow({show:false, webPreferences:{preload:path.resolve(__dirname,'../src/preload.js')}});
  await launcher.loadURL('about:blank');
  let w;
  const run = s => w.webContents.executeJavaScript(s);
  async function open(skin,zh) {
    const req = {target:'user',who:zh?'自己':'You',zh,skin};
    await launcher.webContents.executeJavaScript("desk.invoke('creator:open',"+JSON.stringify(req)+")");
    w = BrowserWindow.getAllWindows().find(b => b!==launcher);
    await wait(300);
  }
  async function capture(name) {
    await wait(180);
    fs.writeFileSync(path.join(out,name+'.png'),(await w.webContents.capturePage()).toPNG());
    log.push([name,await run("[innerWidth,innerHeight,$('notice').textContent,document.querySelector('section').scrollHeight-document.querySelector('section').clientHeight]")]);
  }
  async function click(id) {
    await run("$('"+id+"').click()");
    for(let i=0;i<80;i++) { if(!await run('busy')) return; await wait(50); }
    throw Error(id+' timed out');
  }
  await open('office',true);
  await capture('empty');
  assert.ok(await run("$('save').disabled && $('target').textContent.includes('自己')"));
  const drop = async (files,paste=false) => {
    await run(`(async()=>{
      const dt=new DataTransfer();
      for(const n of ${JSON.stringify(files)}) {
        const c=document.createElement('canvas');c.width=n==='sheet'?96:48;c.height=44;
        for(let i=0;i<c.width/48;i++) Sprites.drawCharacterAt(c.getContext('2d'),2,i*48-5,-10,'office','walk',i+Number(n||0)||i,Sprites.colorsFor('demo'),1,{prop:false});
        dt.items.add(new File([await new Promise(r=>c.toBlob(r))],n+'.png',{type:'image/png'}));
      }
      const ev=${paste?"new ClipboardEvent('paste',{bubbles:true,clipboardData:dt})":"new DragEvent('drop',{bubbles:true,dataTransfer:dt})"};
      document.body.dispatchEvent(ev);
    })()`);
    for(let i=0;i<80 && await run('busy');i++) await wait(50);
  };
  await drop([0],true);
  assert.equal(await run("motion.rest.frames.length"),1);
  await run("document.querySelector('#actions [value=walk]').click()");
  await drop([3,2,1,0]);
  await capture('walk');
  assert.equal(await run("motion.walk.frames.length"),4);
  await click('play');
  assert.ok(await run('!playing && selected===visible'));
  await click('duplicate');
  assert.equal(await run("motion.walk.frames.length"),5);
  await click('undo');
  await click('sheet');
  await run("$('w').value=47");
  await drop(['sheet']);
  assert.ok(await run("$('notice').classList.contains('error') && motion.walk.frames.length===4"));
  await run("$('w').value=48");
  await drop(['sheet']);
  assert.equal(await run('motion.walk.frames.length'),2);
  await click('undo');
  await click('sheet');
  await run("document.querySelector('#scenes [value=island]').click()");
  await capture('island');
  await run("document.querySelector('#scenes [value=room]').click()");
  await capture('room');
  assert.ok(await run("$('room').getContext('2d').getImageData(100,100,90,70).data.some(Boolean)"));
  await run("$('name').value='Mori'");
  await capture('preview');
  for(const id of ['save','bundle','png','template']) await click(id);
  await capture('saved');
  const pkg=fs.readFileSync(path.join(out,'test.deskmate'),'utf8');
  assert.ok(fs.readFileSync(path.join(out,'test.png')).readUInt32BE(0)===0x89504e47);
  assert.ok(fs.readFileSync(path.join(out,'test.aseprite')).equals(fs.readFileSync(path.resolve(__dirname,'../src/creator/Deskmates.aseprite'))));
  w.destroy();
  store.flush();
  const restored = new Store(), actors = new Actors(restored);
  const {skin}=actors.resolveLook({id:'user',kind:'user'});
  clearInterval(actors.timer);
  assert.match(skin,/^draw:/);
  const list = restored.settings.characters.drawings;
  assert.deepEqual(list.find(d=>'draw:'+d.id===skin).art.motion, JSON.parse(pkg).motion);
  S.useDrawings(list);
  assert.ok(S.hasMotion(skin,'walk'));
  await open(skin,false);
  w.setContentSize(760,550);
  await run("document.querySelector('#actions [value=walk]').click()");
  await capture('reopened');
  assert.equal(await run("motion.walk.frames.length"),4);
  const pixels = await run(`(()=>{
    Sprites.useDrawings(${JSON.stringify(list)});
    const c=document.createElement('canvas');c.width=64;c.height=56;
    return [0,...motion.walk.frames.map(f=>f.ms)].map((_,i,a)=>{
      const ctx=c.getContext('2d');ctx.clearRect(0,0,64,56);
      Sprites.drawCharacterAt(ctx,2,0,0,'${skin}','walk',0,Sprites.colorsFor('demo'),1,{elapsed:a.slice(0,i+1).reduce((x,y)=>x+y),prop:false});
      return c.toDataURL();
    });
  })()`);
  assert.ok(new Set(pixels).size>1,'walk frames must change');
  assert.equal(pixels[0],pixels.at(-1));
  await run("load([new File(["+JSON.stringify(pkg)+"],'art.deskmate')])");
  assert.deepEqual(await run('motion'),JSON.parse(pkg).motion);
  assert.ok(!log.some(x=>typeof x==='string'&&x.startsWith('error:')));
  log.push('PASS: paste, drop, grid validation, undo, scenes, save/equip, export, reload, rendered walk loop');
}
app.whenReady().then(test).catch(e=>log.push(String(e.stack))).finally(()=>{
  fs.writeFileSync(path.join(out,'result.json'), JSON.stringify(log,null,2));
  app.exit(String(log.at(-1)).startsWith('PASS')?0:1);
});
