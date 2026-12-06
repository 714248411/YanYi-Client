import {clientToElement} from '../novnc/core/util/element.js';

// Local view transforms stay separate from noVNC's framebuffer scale. Only the
// small coordinate adapter in element.js knows about the outer zoom/rotation.
export function createRemoteControls(viewport, remote, rfb, initialTurns, afterRightClick) {
    rfb._gestures.moveThreshold = 12;
    const byId = id => document.getElementById(id);
    const hint = byId('mode-hint'), value = byId('zoom-value');
    let zoom = 1, turns = initialTurns % 4, x = 0, y = 0;
    let armed = false, rightDown = false, tabletMode = false, native = false;
    let mouseDrag, gesture, stopped = false;
    let maxX = 0, maxY = 0;
    const canvas = () => remote.querySelector('canvas');
    const clamp = (n, a, b) => Math.max(a, Math.min(b, n));
    const zoomed = () => zoom > 1.001;
    function panBy(dx, dy) {
        x = clamp(x + dx, -maxX, maxX);
        y = clamp(y + dy, -maxY, maxY);
        remote.style.transform = `translate(-50%,-50%) translate(${x}px,${y}px) rotate(${turns * 90}deg) scale(${zoom})`;
    }
    function paint() {
        const c = canvas(), odd = turns % 2;
        if (c && viewport.clientWidth && viewport.clientHeight) {
            const limit = gap => zoom < 1 ? Math.abs(gap) / 2 : Math.max(0, gap / 2);
            maxX = limit((odd ? c.clientHeight : c.clientWidth) * zoom - viewport.clientWidth);
            maxY = limit((odd ? c.clientWidth : c.clientHeight) * zoom - viewport.clientHeight);
            c.dataset.yanyiTurns = String(turns); c.dataset.yanyiZoom = String(zoom);
        }
        panBy(0, 0);
        rfb._gestures.localPanThreshold = native && zoomed() ? 6 : null;
        value.textContent = Math.round(zoom * 100) + '%';
        byId('zoom-out').disabled = zoom <= .15; byId('zoom-in').disabled = zoom >= 4;
        viewport.classList.toggle('panning', zoomed());
        hint.textContent = armed ? '轻点执行右键 · 放大后拖动只移动画面' : zoomed() ? (native ? '单指拖动画面 · 双击打开 · 长按右键' : '拖动调整显示位置 · 轻点操作远端') : tabletMode ? '单指滑动页面 · 双指缩放画面' : '';
        hint.hidden = !armed && !zoomed() && !tabletMode;
    }
    function resize() {
        const w = viewport.clientWidth, h = viewport.clientHeight;
        if (!w || !h) return;
        remote.style.width = (turns % 2 ? h : w) + 'px';
        remote.style.height = (turns % 2 ? w : h) + 'px';
        paint();
    }
    function setZoom(next, at) {
        next = clamp(next, .15, 4);
        if (next !== zoom) rfb._gestureLastTapTime = null;
        const rect = viewport.getBoundingClientRect();
        const px = at ? at.x - rect.left - rect.width / 2 : 0;
        const py = at ? at.y - rect.top - rect.height / 2 : 0;
        x = px - (px - x) * next / zoom; y = py - (py - y) * next / zoom;
        zoom = next; paint();
    }
    byId('zoom-in').onclick = () => setZoom(zoom * 1.25);
    byId('zoom-out').onclick = () => setZoom(zoom / 1.25);
    byId('zoom-fit').onclick = () => { release(); zoom = 1; x = y = 0; paint(); };
    byId('rotate').onclick = () => { release(); turns = (turns + 1) % 4; x = y = 0; resize(); };

    // Pin noVNC internals here, rather than modifying its mouse/gesture state
    // machine. Always pair mapped right-button down with its corresponding up.
    const sendButton = rfb._handleMouseButton.bind(rfb);
    rfb._handleMouseButton = (px, py, mask) => {
        if (armed && (mask & 1)) rightDown = true;
        sendButton(px, py, rightDown ? (mask & ~1) | (mask & 1 ? 4 : 0) : mask);
        if (rightDown && !(mask & 1)) {
            rightDown = false;
            rfb._gestureLastTapTime = null;
            afterRightClick();
        }
    };
    function release() {
        if (rfb._mouseButtonMask) sendButton(rfb._mousePos.x, rfb._mousePos.y, 0);
        rfb._gestureLastTapTime = null;
        rightDown = false; mouseDrag = gesture = null;
    }
    function scroll(state, cx, cy) {
        let dx = cx - state.cx, dy = cy - state.cy;
        for (let i = 0; i < turns; i++) [dx, dy] = [dy, -dx];
        state.scroll += dy; state.cx = cx; state.cy = cy;
        const pos = clientToElement(cx, cy, canvas());
        let steps = Math.min(8, Math.floor(Math.abs(state.scroll) / 24));
        const direction = Math.sign(state.scroll), mask = direction > 0 ? 8 : 16;
        while (steps-- > 0) {
            sendButton(pos.x, pos.y, mask); sendButton(pos.x, pos.y, 0);
            state.scroll -= direction * 24;
        }
    }
    // A touch retains its original DOM target even after the desktop moves under it.
    const onDesktop = target => target === viewport || remote.contains(target);
    let borderGesture = false, previousPair;
    function pair(touches) {
        if (touches.length !== 2) return null;
        const [a, b] = touches;
        return {x:(a.clientX+b.clientX)/2, y:(a.clientY+b.clientY)/2,
            span:Math.max(1, Math.hypot(a.clientX-b.clientX, a.clientY-b.clientY)),
            ids:[a.identifier,b.identifier].sort().join(',')};
    }
    function borderTouch(e) {
        if (stopped) return;
        const touches = [...e.touches].filter(t => onDesktop(t.target));
        if (!borderGesture) {
            if (e.type !== 'touchstart' || touches.length !== 2 || touches.every(t => t.target === canvas())) return;
            interruptTouch();
            borderGesture = true;
        }
        if (![...e.changedTouches].some(t => onDesktop(t.target))) return;
        e.preventDefault(); e.stopImmediatePropagation();
        const next = pair(touches);
        if (next && previousPair?.ids === next.ids && e.type === 'touchmove') {
            setZoom(zoom * next.span / previousPair.span, previousPair);
            panBy(next.x - previousPair.x, next.y - previousPair.y);
        }
        previousPair = next;
        if (!touches.length) borderGesture = false;
    }
    for (const type of ['touchstart','touchmove','touchend','touchcancel'])
        viewport.addEventListener(type, borderTouch, {capture:true, passive:false});
    viewport.addEventListener('wheel', e => {
        if (!e.ctrlKey || !canvas() || !onDesktop(e.target)) return;
        e.preventDefault(); e.stopImmediatePropagation();
        setZoom(zoom * Math.exp(-e.deltaY * .002), {x:e.clientX, y:e.clientY});
    }, {capture:true, passive:false});
    viewport.addEventListener('pointerdown', e => {
        if (e.pointerType === 'touch' || e.button !== 0 || e.target !== canvas() || (!zoomed() && !tabletMode) || stopped) return;
        e.preventDefault(); e.stopImmediatePropagation();
        mouseDrag = {id:e.pointerId, cx:e.clientX, cy:e.clientY, startX:e.clientX, startY:e.clientY, scroll:0, moved:false, pan:zoomed()};
        viewport.setPointerCapture(e.pointerId);
    }, true);
    viewport.addEventListener('pointermove', e => {
        if (mouseDrag?.id !== e.pointerId) return;
        e.preventDefault(); e.stopImmediatePropagation();
        const d = mouseDrag;
        if (Math.hypot(e.clientX - d.startX, e.clientY - d.startY) > 6) d.moved = true;
        if (!d.moved) return;
        if (d.pan) { panBy(e.clientX - d.cx, e.clientY - d.cy); d.cx = e.clientX; d.cy = e.clientY; }
        else scroll(d, e.clientX, e.clientY);
    }, true);
    function endMouse(e) {
        if (mouseDrag?.id !== e.pointerId) return;
        e.preventDefault(); e.stopImmediatePropagation();
        if (e.type === 'pointerup' && !mouseDrag.moved) {
            const p = clientToElement(e.clientX, e.clientY, canvas());
            rfb._handleMouseButton(p.x, p.y, 1); rfb._handleMouseButton(p.x, p.y, 0);
        }
        mouseDrag = null;
    }
    viewport.addEventListener('pointerup', endMouse, true);
    viewport.addEventListener('pointercancel', endMouse, true);
    viewport.addEventListener('lostpointercapture', endMouse, true);
    for (const type of ['gesturestart', 'gesturemove', 'gestureend']) viewport.addEventListener(type, e => {
        const d = e.detail;
        if (type === 'gesturestart' && d.type !== 'onetap') rfb._gestureLastTapTime = null;
        if (native && d.type === 'longpress') {
            e.preventDefault(); e.stopImmediatePropagation();
            if (type === 'gesturestart' && !stopped) {
                release();
                const pos = clientToElement(d.clientX, d.clientY, canvas());
                rfb._fakeMouseMove(e, pos.x, pos.y);
                sendButton(pos.x, pos.y, 4);
                sendButton(pos.x, pos.y, 0);
                if (armed) afterRightClick();
            }
            return;
        }
        const local = d.type === 'pinch' || d.type === 'twodrag' || (zoomed() && ['drag','longpress'].includes(d.type));
        const scrolling = tabletMode && native && !zoomed() && !armed && d.type === 'drag';
        if (!local && !scrolling) return;
        e.preventDefault(); e.stopImmediatePropagation();
        if (stopped) return;
        if (type === 'gesturestart') {
            release();
            gesture = {cx:d.clientX, cy:d.clientY, mx:d.magnitudeX || 0, my:d.magnitudeY || 0,
                distance:Math.max(1, Math.hypot(d.magnitudeX, d.magnitudeY)), scroll:0};
        } else if (type === 'gesturemove' && gesture) {
            if (d.type === 'pinch') {
                const distance = Math.max(1, Math.hypot(d.magnitudeX, d.magnitudeY));
                setZoom(zoom * distance / gesture.distance, {x:d.clientX, y:d.clientY}); gesture.distance = distance;
            } else if (scrolling) scroll(gesture, d.clientX, d.clientY);
            else if (d.type === 'twodrag') {
                panBy(d.magnitudeX - gesture.mx, d.magnitudeY - gesture.my);
                gesture.mx = d.magnitudeX; gesture.my = d.magnitudeY;
            } else {
                panBy(d.clientX - gesture.cx, d.clientY - gesture.cy);
                gesture.cx = d.clientX; gesture.cy = d.clientY;
            }
        } else if (type === 'gestureend') gesture = null;
    }, true);
    viewport.addEventListener('touchcancel', () => { rfb._gestureLastTapTime = null; }, true);
    const observer = new ResizeObserver(resize);
    observer.observe(viewport); observer.observe(rfb._canvas);
    function interruptTouch() {
        borderGesture = false; previousPair = null;
        rfb._gestures.cancel();
        release();
    }
    function onVisibilityChange() { if (document.hidden) interruptTouch(); }
    window.addEventListener('blur', interruptTouch);
    document.addEventListener('visibilitychange', onVisibilityChange);
    resize();
    return {
        resize,
        setMode(mode) {
            interruptTouch();
            armed = mode === 'right';
            tabletMode = mode === 'tablet';
            paint();
        },
        capabilities(isNative) {
            if (native !== isNative) {
                interruptTouch();
                native = isNative;
                rfb.touchDoubleTap = native ? {timeout: 320, distance: 6} : null;
                rfb._gestures.longPressTimeout = native ? 500 : 1000;
                paint();
            }
        },
        close() {
            window.removeEventListener('blur', interruptTouch);
            document.removeEventListener('visibilitychange', onVisibilityChange);
            interruptTouch(); stopped = true;
            observer.disconnect();
        },
    };
}
