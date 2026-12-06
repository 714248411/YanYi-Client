import assert from 'node:assert/strict';
import fs from 'node:fs';
let pages;
for (let i=0;i<80;i++) { try {pages=await (await fetch('http://127.0.0.1:41999/json/list')).json();if(pages.some(p=>p.type==='page'))break;}catch{}await new Promise(r=>setTimeout(r,100)); }
const ws=new WebSocket(pages.find(p=>p.type==='page').webSocketDebuggerUrl);
await new Promise(r=>ws.onopen=r);
let serial=0; const pending=new Map(),errors=[];
ws.onmessage=e=>{const v=JSON.parse(e.data),p=pending.get(v.id);if(p){pending.delete(v.id);v.error?p.reject(v.error):p.resolve(v.result);}if(v.method==='Runtime.exceptionThrown')errors.push(v.params.exceptionDetails);};
function send(method,params={}){const id=++serial;return new Promise((resolve,reject)=>{pending.set(id,{resolve,reject});ws.send(JSON.stringify({id,method,params}));});}
async function evaluate(expression){const r=await send('Runtime.evaluate',{expression,awaitPromise:true,returnByValue:true});assert(!r.exceptionDetails,JSON.stringify(r.exceptionDetails));return r.result.value;}
const pause=ms=>new Promise(r=>setTimeout(r,ms));
async function until(expression){for(let i=0;i<100;i++){if(await evaluate(expression))return;await pause(100);}throw Error('Timed out: '+expression+'\n'+JSON.stringify(errors));}
async function click(x,y){await send('Input.dispatchMouseEvent',{type:'mousePressed',x,y,button:'left',buttons:1,clickCount:1});await send('Input.dispatchMouseEvent',{type:'mouseReleased',x,y,button:'left',buttons:0,clickCount:1});}
await send('Runtime.enable');
await until(`document.querySelector('#remote canvas')?.width > 100 && document.querySelector('#message')?.hidden && !!document.querySelector('#pad').contentWindow.gkme?.conn.connected`);
await until(`!document.querySelector('[data-gkme="layout"]').disabled`);
assert.equal(await evaluate(`document.querySelector('#settings').getBoundingClientRect().right > document.querySelector('#viewport').getBoundingClientRect().right`),true);
await evaluate(`(async()=>{window.probe = await (await fetch('/probe')).json();return true;})()`);
for(let turn=0;turn<4;turn++) {
  const at=await evaluate(`(()=>{const c=document.querySelector('#remote canvas'),r=c.getBoundingClientRect(),t=Number(c.dataset.yanyiTurns||0);let x=probe.x/(probe.w-1)*(c.clientWidth-1)-c.clientWidth/2,y=probe.y/(probe.h-1)*(c.clientHeight-1)-c.clientHeight/2;for(let i=0;i<t;i++)[x,y]=[-y,x];return {x:r.left+r.width/2+x,y:r.top+r.height/2+y,turn:t};})()`);
  assert.equal(at.turn,turn);
  await click(at.x,at.y);await pause(200);
  const count=await evaluate(`(async()=>(await(await fetch('/probe-log')).text()).split('click').length-1)()`);
  assert.equal(count,turn+1,JSON.stringify({at,count}));
  await evaluate(`document.querySelector('#rotate').click();true`); await pause(160);
}
await evaluate(`document.querySelector('[data-gkme="macros"]').click();true`);await pause(300);
assert.equal(await evaluate(`document.querySelector('#pad').contentWindow.gkme._category`),'macros');
await evaluate(`document.querySelector('[data-gkme="layout"]').click();true`);await pause(300);
assert(await evaluate(`document.querySelector('#pad').contentWindow.gkme.editor.isOpen`));
await evaluate(`(async()=>{const a=document.querySelector('#pad').contentWindow.gkme;await a._addControl('btnMacroRect');const b=a.layout.buttons.at(-1);const m=a.macroRepository.save({id:'qa-native-rfb',name:'QA native macro',durationMs:180,events:[{type:'KEY',code:4,pressed:true,timeMs:0},{type:'KEY',code:4,pressed:false,timeMs:120}]});a.macros=a.macroRepository.list();b.macroId=m.id;b.macroLongPress=false;a._saveCurrentPreset();window.qaButton=b;return true;})()`);
await evaluate(`document.querySelector('#pad-close').click();true`);await pause(200);
// Put Windows focus back on the harmless target before playing the macro.
const at=await evaluate(`(()=>{const c=document.querySelector('#remote canvas'),r=c.getBoundingClientRect();return {x:r.left+probe.x/(probe.w-1)*(r.width-1),y:r.top+probe.y/(probe.h-1)*(r.height-1)};})()`);
await click(at.x,at.y);await pause(100);
await evaluate(`document.querySelector('#pad').contentWindow.gkme._onMacroButtonUp(qaButton);true`);
await until(`(async()=>(await(await fetch('/probe-log')).text()).includes('up:A'))()`);
// Reload the viewer: noVNC reconnects locally while the attended host remains active.
await evaluate(`location.reload();true`);await pause(500);
await until(`document.querySelector('#remote canvas')?.width > 100 && !!document.querySelector('#pad').contentWindow.gkme?.conn.connected`);
await until(`!document.querySelector('[data-gkme="pad"]').disabled`);
assert(await evaluate(`!!document.querySelector('#pad').contentWindow.gkme.macroRepository.load('qa-native-rfb')`));
await evaluate(`document.querySelector('[data-gkme="pad"]').click();true`);await pause(300);
if(process.env.YANYI_TEST_SCREENSHOT){const shot=await send('Page.captureScreenshot',{format:'png'});fs.writeFileSync(process.env.YANYI_TEST_SCREENSHOT,Buffer.from(shot.data,'base64'));}
await send('Emulation.setDeviceMetricsOverride',{width:430,height:780,deviceScaleFactor:1,mobile:true});
await evaluate(`location.search='mobile=1';true`);await pause(500);
await until(`document.querySelector('#remote canvas')?.width > 100 && !!document.querySelector('#pad').contentWindow.gkme?.conn.connected && !!document.querySelector('#fps-handle')`);
assert.equal(await evaluate(`document.elementFromPoint(200,390).tagName`),'CANVAS');
await until(`!document.querySelector('[data-gkme="macros"]').disabled`);
await evaluate(`document.querySelector('#settings-open').click();document.querySelector('[data-gkme="macros"]').click();true`);await pause(250);
assert.equal(await evaluate(`document.querySelector('#pad').contentWindow.gkme._category`),'macros');
await evaluate(`document.querySelector('#settings-close').click();true`);
assert.equal(await evaluate(`document.elementFromPoint(200,390).tagName`),'CANVAS');
await evaluate(`fetch('/test-pattern');true`);
await until(`document.querySelector('#remote canvas')?.width === 320 && document.querySelector('#remote canvas').getContext('2d').getImageData(80,60,1,1).data[0] > 200`);
const colors=await evaluate(`(()=>{const c=document.querySelector('#remote canvas').getContext('2d');return [[80,60],[240,60],[80,180],[240,180]].map(([x,y])=>Array.from(c.getImageData(x,y,1,1).data).slice(0,3));})()`);
const expected=[[220,30,30],[30,210,30],[30,30,220],[220,210,30]];
colors.forEach((color,i)=>color.forEach((v,j)=>assert(Math.abs(v-expected[i][j])<12,JSON.stringify(colors))));
assert.deepEqual(errors,[]);
console.log('PASS: real Windows capture -> noVNC; four-quadrant JPEG accuracy; clicks in all 4 rotations -> native target; right sidebar -> layout/macros; saved GKME macro -> native A down/up; viewer reconnect; mobile drawer/hit-testing.');
await send('Browser.close').catch(()=>{});ws.close();
