import {clientToElement} from '../novnc/core/util/element.js';

// Keep motion, held buttons and the scroll gesture independent. The pointer
// is drawn in viewport coordinates and mapped through the same rotation as taps.
export function createVirtualTrackpad(viewport, remote, rfb, closeMode) {
    const surface = document.getElementById('trackpad-surface');
    const cursor = document.getElementById('trackpad-cursor');
    const toggle = document.getElementById('trackpad-open');
    const fingers = new Map(), held = new Map();
    let x = .5, y = .5, scroll = 0, pending = 0, mayTap = false;
    function point() {
        const canvas = remote.querySelector('canvas');
        if (!canvas || !canvas.clientWidth || surface.hidden) return null;
        const area = viewport.getBoundingClientRect(), box = canvas.getBoundingClientRect();
        const left = Math.max(area.left, box.left), top = Math.max(area.top, box.top);
        const width = Math.min(area.right, box.right) - left, height = Math.min(area.bottom, box.bottom) - top;
        if (width < 1 || height < 1) return null;
        const cx = left + x * (width - 1), cy = top + y * (height - 1);
        cursor.style.left = (cx - area.left) + 'px';
        cursor.style.top = (cy - area.top) + 'px';
        return {pos: clientToElement(cx, cy, canvas), width, height};
    }
    function send(extra = 0) {
        cancelAnimationFrame(pending);
        pending = 0;
        const at = point();
        if (!at) return;
        for (const mask of held.values()) extra |= mask;
        rfb._handleMouseButton(at.pos.x, at.pos.y, extra);
    }
    function reset() {
        cancelAnimationFrame(pending);
        pending = 0;
        if (held.size) { held.clear(); send(); }
        fingers.clear();
        mayTap = false;
        scroll = 0;
    }
    function setActive(active) {
        reset();
        surface.hidden = !active;
        toggle.setAttribute('aria-pressed', String(active));
        if (active) point();
    }
    const close = document.getElementById('trackpad-close');
    close.onclick = () => {
        closeMode();
        toggle.focus({preventScroll: true});
    };
    surface.onpointerdown = e => {
        if (close.contains(e.target)) return;
        if (e.button !== 0) return;
        const button = e.target.closest('[data-mask]');
        if (button) {
            mayTap = false;
            const mask = Number(button.dataset.mask);
            if (mask >= 8) { send(mask); send(); }
            else { held.set(e.pointerId, mask); send(); }
        } else {
            mayTap = fingers.size === 0 && held.size === 0;
            fingers.set(e.pointerId, {x: e.clientX, y: e.clientY, distance: 0});
        }
        surface.setPointerCapture(e.pointerId);
        e.preventDefault();
    };
    surface.onpointermove = e => {
        const finger = fingers.get(e.pointerId);
        if (!finger) return;
        const dx = e.clientX - finger.x, dy = e.clientY - finger.y;
        finger.x = e.clientX; finger.y = e.clientY;
        finger.distance += Math.hypot(dx, dy);
        if (fingers.size >= 2) {
            mayTap = false;
            scroll += dy / fingers.size;
            const ticks = Math.min(8, Math.floor(Math.abs(scroll) / 22));
            for (let i = 0; i < ticks; i++) { send(scroll > 0 ? 16 : 8); send(); }
            scroll -= Math.sign(scroll) * ticks * 22;
        } else if (finger.distance > 3 || held.size) {
            mayTap = false;
            const at = point();
            if (!at) return;
            x = Math.max(0, Math.min(1, x + dx / at.width));
            y = Math.max(0, Math.min(1, y + dy / at.height));
            if (!pending) pending = requestAnimationFrame(() => send());
        }
    };
    function finish(e) {
        if (held.delete(e.pointerId)) send();
        if (fingers.delete(e.pointerId) && e.type === 'pointerup' && mayTap && fingers.size === 0) {
            send(1); send();
        }
        mayTap = false;
        scroll = 0;
    }
    surface.onpointerup = surface.onpointercancel = surface.onlostpointercapture = finish;
    surface.querySelectorAll('[data-mask]').forEach(button => {
        button.onclick = e => {
            if (e.detail === 0) { send(Number(button.dataset.mask)); send(); }
        };
    });
    new ResizeObserver(point).observe(viewport);
    window.addEventListener('blur', reset);
    document.addEventListener('visibilitychange', () => { if (document.hidden) reset(); });
    return {setActive, get active() { return !surface.hidden; }};
}
