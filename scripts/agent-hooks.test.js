'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const http = require('node:http');
const fs = require('node:fs');
const { spawn } = require('node:child_process');
const os = require('node:os');
const path = require('node:path');
const windows = process.platform === 'win32';
const input = '{"cwd":"中文","session_id":"test & % ^ !","value":"$()"}';
function run(command, ps = false) {
  const proc = ps ? spawn('powershell.exe',['-NoProfile','-NonInteractive','-Command',command+'; exit $LASTEXITCODE'], {windowsHide:true})
    : spawn(command, {shell:true,windowsHide:true});
  let out='', err='';
  proc.stdout.on('data',b=>out+=b);
  proc.stderr.on('data',b=>err+=b);
  proc.stdin.end(input);
  return new Promise((resolve,reject)=>{
    proc.once('error',reject);
    proc.once('close',code=>resolve({code,out,err}));
  });
}
test('Deskmates hooks deliver JSON, tolerate downtime, and leave other commands alone',async t=>{
  const tmp=fs.mkdtempSync(path.join(os.tmpdir(),'desk-hooks-'));
  const requests=[];
  const server=http.createServer((req,res)=>{
    let data='';
    req.setEncoding('utf8');
    req.on('data',s=>data+=s);
    req.on('end',()=>{
      requests.push([req.url,req.headers['content-type'],data]);
      if(req.url.endsWith('/Stop')) return;
      res.end('must not reach the hook runner');
    });
  });
  await new Promise(r=>server.listen(0,'127.0.0.1',r));
  const port=server.address().port;
  const old=process.env.DESKMATES_PORT;
  process.env.DESKMATES_PORT=String(port);
  t.after(()=>{
    server.close();
    if(old==null) delete process.env.DESKMATES_PORT; else process.env.DESKMATES_PORT=old;
    for(const f of fs.readdirSync(tmp)) fs.unlinkSync(path.join(tmp,f));
    fs.rmdirSync(tmp);
  });
  const hooks=require('../src/main/agent-hooks');
  const expected={code:0,out:'',err:''};
  const file=path.join(tmp,'codex.json');
  hooks.AGENTS.codex.file=file;
  hooks.AGENTS.agy.file=path.join(tmp,'agy.json');
  assert.equal(hooks.upgrade('codex'),0);
  assert.ok(!fs.existsSync(file));
  const legacy=(agent,event)=>(windows?'curl.exe':'curl')+' -s --connect-timeout 1 -m 2 -H "Content-Type: application/json" --data-binary "@-" http://127.0.0.1:'+port+'/agent/'+agent+'/'+event;
  const other={type:'command',command:'echo example'};
  const mine={type:'command',command:legacy('codex','PreToolUse'),timeout:3};
  fs.writeFileSync(file,JSON.stringify({hooks:{PreToolUse:[{matcher:'abc',hooks:[other,mine]}]}}));
  assert.equal(hooks.upgrade('codex'),1);
  assert.equal(hooks.upgrade('codex'),0);
  const read=()=>JSON.parse(fs.readFileSync(file,'utf8')).hooks;
  const group=read().PreToolUse[0];
  assert.equal(group.matcher,'abc');
  assert.deepEqual(group.hooks[0],other);
  assert.equal(group.hooks[1].timeout,3);
  assert.deepEqual(Object.keys(read()),['PreToolUse']);
  const cmd=group.hooks[1].command;
  assert.deepEqual(await run(cmd),expected);
  assert.deepEqual(requests.pop(),['/agent/codex/PreToolUse','application/json',input]);
  if(windows) {
    assert.deepEqual(await run(cmd,true),expected);
    assert.deepEqual(requests.pop(),['/agent/codex/PreToolUse','application/json',input]);
  }
  assert.ok(hooks.set('codex',true).installed);
  assert.equal(read().PreToolUse[1].hooks[0].command,cmd);
  assert.deepEqual(await run(read().Stop[0].hooks[0].command),expected);
  assert.equal(requests.pop()[0],'/agent/codex/Stop');
  assert.equal((await run(cmd.replace(' -q ',' -q --invalid-option-deskmates '))).code,2);
  const agy=hooks.AGENTS.agy.file;
  fs.writeFileSync(agy,JSON.stringify({other,deskmates:{Stop:[{type:'command',command:legacy('agy','Stop')}],PreToolUse:[{hooks:[{type:'command',command:legacy('agy','PreToolUse')}]}]}}));
  assert.equal(hooks.upgrade('agy'),2);
  assert.deepEqual(JSON.parse(fs.readFileSync(agy)).other,other);
  await new Promise(r=>server.close(r));
  const before=await run(mine.command);
  t.diagnostic('Offline exit before migration: '+before.code);
  assert.ok([7,28].includes(before.code));
  assert.deepEqual(await run(cmd),expected);
  if(windows) assert.deepEqual(await run(cmd,true),expected);
  assert.deepEqual(await run(JSON.parse(fs.readFileSync(agy)).deskmates.Stop[0].command),expected);
  hooks.set('codex',false);
  assert.deepEqual(read().PreToolUse[0].hooks,[other]);
});
