// Map GKME's effective output, including macro playback, to the assisted display.
(() => {
  const storage = 'yanyi.gkme.touchMap.v1';
  let bindings = {};
  try { bindings = JSON.parse(localStorage.getItem(storage)) || {}; } catch (_) {}
  let previous = new Set(), binding = false, selected = null;
  const tools = document.createElement('div');
  tools.style.cssText = 'position:fixed;bottom:2px;left:50%;transform:translateX(-50%);z-index:15;background:#222;color:white';
  const button = document.createElement('button');
  button.textContent = '映射到远端触点';
  tools.appendChild(button);
  document.body.appendChild(tools);
  const overlay = document.createElement('div');
  overlay.style.cssText = 'position:fixed;inset:0;background:#282828;z-index:10000;display:none;align-items:center;justify-content:center;flex-direction:column;color:white';
  const hint = document.createElement('span'), target = document.createElement('img'), cancel = document.createElement('button');
  target.alt = '点击对应的远端位置';
  target.style.cssText = 'display:block;max-width:95%;max-height:78%;width:auto;height:auto;touch-action:none';
  const fallback = 'data:image/svg+xml,' + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="640" height="360"><rect width="100%" height="100%" fill="#444"/><path d="M320 0v360M0 180h640" stroke="#999"/></svg>');
  cancel.textContent = '取消';
  overlay.append(hint, target, cancel); document.body.appendChild(overlay);
  function finish() {
    binding=false;selected=null;overlay.style.display='none';button.textContent='映射到远端触点';
  }
  cancel.onclick = finish;
  button.onclick = () => {
    if (binding) return finish();
    binding=true;button.textContent='按要绑定的键（点此取消）';
  };
  target.onpointerdown = e => {
    if (!selected) return;
    const r=target.getBoundingClientRect();
    bindings[selected]=[Math.round(10000*(e.clientX-r.left)/r.width),Math.round(10000*(e.clientY-r.top)/r.height)];
    localStorage.setItem(storage,JSON.stringify(bindings));finish();
  };
  function keys(s) {
    const active = new Set();
    for (const field of ['buttons','dpad','mouseButtons','modifiers']) {
      for(let i=0;i<32;i++) if((s[field]>>>i)&1) active.add(field+i);
    }
    for(const code of s.scanCodes)active.add('key'+code);
    for(const field of ['leftTrigger','rightTrigger'])if(s[field]>32)active.add(field);
    for(const field of ['leftStickX','leftStickY','rightStickX','rightStickY'])if(Math.abs(s[field])>12000)active.add(field+Math.sign(s[field]));
    return active;
  }
  window.yanyiAssist={setLive(live){
    button.textContent=live?'映射到远端触点':'设置触点映射（离线）';
  },input(s,ws){
    const active=keys(s);
    if(ws && ws.readyState===1 && ws.yanyiNative && !binding) {
      for(const [set,other,down] of [[previous,active,0],[active,previous,1]]){
        for(const key of set) {
          if(other.has(key)||bindings[key])continue;
          const m=/^(key|modifiers|mouseButtons)(\d+)$/.exec(key);
          if(m)ws.send((m[1]==='mouseButtons'?'mb':'key')+' '+(Number(m[2])+(m[1]==='modifiers'?224:0))+' '+down);
        }
      }
      if(s.mouseDx || s.mouseDy || s.mouseWheel || s.mousePan)ws.send('move '+[s.mouseDx,s.mouseDy,s.mouseWheel,s.mousePan].map(v=>Math.max(-2000,Math.min(2000,v|0))).join(' '));
    }
    for(const key of active) {
      if(previous.has(key))continue;
      if(binding && !selected){
        selected=key;hint.textContent='选择这个键要点击的远端位置';target.onerror=()=>{target.onerror=null;target.src=fallback;};
        target.src='frame?t='+Date.now();overlay.style.display='flex';
      } else if(!binding && bindings[key] && ws && ws.readyState===1){
        ws.send('tap '+bindings[key].join(' '));
      }
    }
    previous=active;
  }};
})();
