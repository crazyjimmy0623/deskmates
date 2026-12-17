// File parsing and layout shared between the isolated Electron and WebKit editors.
(function (S) {
  'use strict';
  const {W,H} = S.ART;
  const aliases = { idle:'rest', stand:'rest', walking:'walk', run:'walk', typing:'type', drawing:'paint', gaming:'game',
    reading:'read', happy:'done', complete:'done', celebrate:'done', grab:'dangle', held:'dangle', drag:'dangle',
    thrown:'throw', getup:'rise', standup:'rise', sleeping:'sleep', dancing:'dance', jumping:'jump',
    待機:'rest',走路:'walk',工作:'work',打字:'type',指令:'command',閱讀:'read',畫畫:'paint',遊戲:'game',玩遊戲:'game',
    等待:'wait',完成:'done',開心:'done',睡覺:'sleep',跳舞:'dance',抓起:'dangle',被抓起:'dangle',甩出:'throw',跌倒:'fall',爬起:'rise',跳躍:'jump' };
  const check = (ok, error='format') => { if (!ok) throw Error(error); };
  function poseFor(name) {
    const tag = String(name).trim().toLowerCase().replace(/[- _]/g,'');
    return S.MOTIONS.includes(tag) ? tag : Object.hasOwn(aliases,tag) ? aliases[tag] : null;
  }
  function grid(width,height,w,h) {
    if (!w && !h) return [{ frame:{x:0,y:0,w:width,h:height} }];
    check(Number.isInteger(w) && Number.isInteger(h) && w>0 && h>0 && width%w===0 && height%h===0,'grid');
    check(width/w * (height/h) <= 180,'limit');
    const out=[];
    for (let y=0;y<height;y+=h) for(let x=0;x<width;x+=w) out.push({frame:{x,y,w,h}});
    return out;
  }
  function layout(rect, width, height) {
    check(!rect.rotated,'rotate');
    const {x,y,w,h}=rect.frame;
    const {x:dx,y:dy}=rect.spriteSourceSize || {x:0,y:0};
    const {w:sw,h:sh}=rect.sourceSize || {w,h};
    check([x,y,w,h,dx,dy,sw,sh].every(n=>Number.isInteger(n)&&n>=0&&n<=16384) &&
      w && h && x+w<=width && y+h<=height && dx+w<=sw && dy+h<=sh,'bounds');
    const scale=Math.min(1,W/sw,H/sh);
    return {x,y,w,h,left:Math.floor((W-Math.round(sw*scale))/2)+Math.round(dx*scale),
      top:H-Math.round(sh*scale)+Math.round(dy*scale),dw:Math.max(1,Math.round(w*scale)),dh:Math.max(1,Math.round(h*scale))};
  }
  function frameFrom(image, rect) {
    const {x,y,w,h,left,top,dw,dh}=layout(rect,image.width,image.height);
    const canvas=document.createElement('canvas');
    canvas.width=W;canvas.height=H;
    const ctx=canvas.getContext('2d',{willReadFrequently:true});
    ctx.imageSmoothingEnabled=false;
    ctx.drawImage(image,x,y,w,h,left,top,dw,dh);
    const rgba=ctx.getImageData(0,0,W,H).data;
    const hex=n=>n.toString(16).padStart(2,'0');
    const pic=[];
    for(let i=0;i<rgba.length;i+=4){
      const a=rgba[i+3];
      pic.push(!a?null:'#'+hex(rgba[i])+hex(rgba[i+1])+hex(rgba[i+2])+(a===255?'':hex(a)));
    }
    return S.packFrame(pic,rect.duration ?? 120);
  }
  function split(frames,tags,pose) {
    const clips={};
    const add=(key,list,mode)=>{clips[key]={frames:list,mode:mode || (['throw','fall','rise','jump','done'].includes(key)?'once':'loop')};};
    if(!tags?.length) add(pose,frames);
    else for(const {name,from,to,direction} of tags){
      const key=poseFor(name);
      check(key && !clips[key],'tag');
      check(Number.isInteger(from)&&Number.isInteger(to)&&from>=0&&to>=from&&to<frames.length,'bounds');
      const list=frames.slice(from,to+1);
      if(direction==='reverse'||direction==='pingpong_reverse')list.reverse();
      add(key,list,String(direction).startsWith('pingpong')?'pingpong':null);
    }
    return clips;
  }
  function shift(clip,dx,dy) {
    check(Number.isInteger(dx) && Number.isInteger(dy),'bounds');
    return {...clip,frames:clip.frames.map(f=>{
      const pixels=Array(W*H).fill(null);
      S.unpackFrame(f).forEach((c,i)=>{
        if (!c) return;
        const x=i%W+dx,y=Math.floor(i/W)+dy;
        check(x>=0&&x<W&&y>=0&&y<H,'clip');
        pixels[y*W+x]=c;
      });
      return S.packFrame(pixels,f.ms);
    })};
  }
  async function read(files,pose,w=0,h=0) {
    files=Array.from(files);
    check(files.length && files.length<=181 && files.reduce((n,f)=>n+f.size,0)<=64*1024*1024,'limit');
    if(files.length===1 && /\.deskmate$/i.test(files[0].name)){
      check(files[0].size<=800000,'limit');
      const data=JSON.parse(await files[0].text());
      check(data.version===1,'version');
      S.decodeMotion(data.motion);
      return {motion:data.motion,name:String(data.name||''),replace:true};
    }
    const json=files.filter(f=>/\.json$/i.test(f.name));
    const png=files.filter(f=>/\.png$/i.test(f.name)||f.type==='image/png').sort((a,b)=>a.name.localeCompare(b.name,'en',{numeric:true}));
    check(png.length && png.length+json.length===files.length && (!json.length||json.length===1&&png.length===1),'pair');
    check(!json.length||json[0].size<=2*1024*1024,'limit');
    const atlas=json.length?JSON.parse(await json[0].text()):null;
    const frames=[];
    for(const f of png){
      const view=new DataView(await f.slice(0,24).arrayBuffer());
      check(view.byteLength===24&&view.getUint32(0)===0x89504e47&&view.getUint32(4)===0x0d0a1a0a,'png');
      const width=view.getUint32(16),height=view.getUint32(20);
      check(width && height && width<=16384 && height<=16384 && width*height<=16777216,'limit');
      const rects=atlas?Object.values(atlas.frames):grid(width,height,w,h);
      check(rects.length&&frames.length+rects.length<=180,'limit');
      const url=URL.createObjectURL(f);
      try{
        const img=new Image();img.src=url;await img.decode();
        check(img.width===width&&img.height===height,'png');
        for(const r of rects) frames.push(frameFrom(img,r));
      }finally{URL.revokeObjectURL(url);}
    }
    const motion=split(frames,atlas?.meta?.frameTags,pose);
    // The Aseprite template includes blank tracks for actions the artist can omit.
    for(const [key,clip] of Object.entries(motion)) {
      if(clip.frames.every(f=>!f.pal.length)) delete motion[key];
    }
    check(Object.keys(motion).length,'empty');
    return {motion,name:png[0].name.replace(/\.png$/i,'')};
  }
  const api={grid,layout,split,shift,read,poseFor};
  if(typeof module!=='undefined') module.exports=api;
  else window.CreatorModel=api;
})(typeof module!=='undefined'?require('../shared/sprites'):window.Sprites);
