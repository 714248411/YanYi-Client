import RFB from '../novnc/core/rfb.js';
import {createFpsDock} from './fps-dock.js';

const opts = await (await fetch('view-options')).json();
const viewport = document.getElementById('viewport'), remote = document.getElementById('remote');
const settings = document.getElementById('settings'), pad = document.getElementById('pad');
const message = document.getElementById('message'), connection = document.getElementById('connection');
const rate = document.querySelector('select'), meter = document.querySelector('output');
const split = document.getElementById('split'), closePad = document.getElementById('pad-close');
const open = document.getElementById('settings-open');
let turns = opts.turns || 0, editing = false, ended = false, rfb, count = 0, dock;
let sentMode, sentVisible;
rate.value = String(opts.fps ?? 30); split.checked = opts.split ?? true;
pad.src = 'gamepad.html';

function preview() {
    const ws = pad.contentWindow.gkme?.conn.ws;
    if (ws?.readyState !== 1 || ended) return;
    const visible = opts.screen && !viewport.hidden && !document.hidden;
    if (sentMode !== rate.value) { ws.send('preview-mode ' + rate.value); sentMode = rate.value; }
    if (sentVisible !== visible) { ws.send('preview-visible ' + Number(visible)); sentVisible = visible; }
    if (rfb) rfb.viewOnly = !visible;
    dock?.visible(visible);
}
function size() {
    const w = viewport.clientWidth, h = viewport.clientHeight, odd = turns % 2;
    remote.style.width = (odd ? h : w) + 'px'; remote.style.height = (odd ? w : h) + 'px';
    remote.style.transform = `translate(-50%,-50%) rotate(${turns * 90}deg)`;
    const canvas = remote.querySelector('canvas');
    if (canvas) canvas.dataset.yanyiTurns = String(turns);
}
function layout() {
    settings.classList.toggle('editing', editing);
    viewport.hidden = !opts.screen || (editing && !split.checked);
    document.body.classList.toggle('pad-only', viewport.hidden);
    pad.hidden = !editing; closePad.hidden = !editing || !opts.screen;
    size(); preview();
}
function showSettings() { settings.classList.remove('mobile-closed'); open.hidden = true; }
function showGkme(page) {
    const app = pad.contentWindow.gkme;
    if (!app || ended) return;
    editing = true; showSettings(); layout();
    if (page === 'layout') app.enterEditMode();
    else if (page === 'macros') { app.openSettings(); app._selectCategory('macros'); }
    else if (page === 'settings') app.openSettings();
    else app.closeSettings();
}
document.querySelectorAll('[data-gkme]').forEach(button => button.onclick = () => showGkme(button.dataset.gkme));
closePad.onclick = () => { editing = false; layout(); };
split.onchange = layout; rate.onchange = preview;
document.getElementById('rotate').onclick = () => { turns = (turns + 1) % 4; size(); };
document.getElementById('settings-close').onclick = () => { editing = false; layout(); settings.classList.add('mobile-closed'); open.hidden = false; };
open.onclick = showSettings;
new ResizeObserver(size).observe(viewport);
document.addEventListener('visibilitychange', preview);
if (opts.mobile) {
    dock = createFpsDock(rate, preview);
    settings.classList.add('mobile-closed'); open.hidden = false;
}
if (opts.screen) {
    const url = new URL('remote', location.href); url.protocol = location.protocol === 'https:' ? 'wss:' : 'ws:';
    rfb = new RFB(remote, url.href);
    rfb.scaleViewport = true; rfb.resizeSession = false; rfb.showDotCursor = true; rfb.background = '#111';
    rfb.addEventListener('connect', () => { connection.textContent = '已连接 · 等待画面'; size(); });
    rfb.addEventListener('disconnect', () => {
        ended = true; connection.textContent = '连接已断开';
        message.hidden = false; message.textContent = '远端已断开，请返回言易重新发起协助。';
        document.querySelectorAll('[data-gkme]').forEach(b => b.disabled = true);
        dock?.visible(false);
    });
    // The pinned noVNC Display hook counts frames actually submitted for painting.
    const flip = rfb._display.flip.bind(rfb._display);
    rfb._display.flip = (...args) => {
        flip(...args); count++; message.hidden = true;
        connection.textContent = '已连接 · 远程画面';
    };
} else { connection.textContent = '已连接 · 仅控制'; editing = true; showSettings(); }
layout();
const timer = setInterval(() => {
    const app = pad.contentWindow.gkme;
    if (app && !ended) document.querySelectorAll('[data-gkme]').forEach(b => b.disabled = false);
    preview();
    meter.textContent = opts.screen ? `显示 ${count} 帧/秒 · 按键优先` : '不共享屏幕';
    dock?.update(count); count = 0;
}, 1000);
window.addEventListener('pagehide', () => { clearInterval(timer); rfb?.disconnect(); });
